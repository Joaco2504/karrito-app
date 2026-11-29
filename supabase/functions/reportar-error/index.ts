import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "@supabase/supabase-js";

const MAX_PAYLOAD_BYTES = 16_384; // 16 KB
const MAX_TECHNICAL_DETAIL_CHARS = 1_000;
const COLOR_ERROR_RED = 15_158_332;
const COLOR_SUPPORT_BLUE = 3_447_003;

const ERROR_CODE_REGEX = /^KRT-[A-Z]{3,4}-\d{2}$/;

const ALLOWED_SUPPORT_REASONS = new Set<string>([
  "Error en la aplicación",
  "Problema con mi cuenta",
  "Consulta sobre suscripción",
  "Sugerencia",
]);

const ALLOWED_PLANS = new Set<string>(["Gratis", "Básico", "Pro"]);

// Sliding-window in-memory anti-spam guard per isolate.
const RATE_WINDOW_MS = 5 * 60 * 1000; // 5 minutes
const MAX_REQUESTS_PER_WINDOW = 12;
const DEDUP_WINDOW_MS = 45 * 1000; // 45 seconds per identical code/IP

const ipRequestTimestamps = new Map<string, number[]>();
const recentErrorKeys = new Map<string, number>();

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "X-Content-Type-Options": "nosniff",
  "Cache-Control": "no-store",
};

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json; charset=utf-8",
    },
  });
}

function sanitizeText(raw: unknown, maxLen: number): string {
  if (typeof raw !== "string") return "";
  const cleaned = raw
    .replace(/\u0000/g, "")
    .replace(/@(everyone|here)/gi, "@ $1")
    .replace(/<@[!&]?\d+>/g, "[mencion]")
    .trim();
  if (cleaned.length <= maxLen) return cleaned;
  return `${cleaned.slice(0, Math.max(0, maxLen - 3))}...`;
}

function getClientIp(req: Request): string {
  const cfIp = req.headers.get("cf-connecting-ip")?.trim();
  if (cfIp) return cfIp;
  const xff = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim();
  if (xff) return xff;
  return "unknown";
}

function checkRateLimit(ip: string, dedupKey: string | null): boolean {
  const now = Date.now();

  // Prune stale maps periodically to keep memory bounded.
  if (ipRequestTimestamps.size > 500) {
    for (const [k, list] of ipRequestTimestamps.entries()) {
      const fresh = list.filter((ts) => now - ts < RATE_WINDOW_MS);
      if (fresh.length === 0) ipRequestTimestamps.delete(k);
      else ipRequestTimestamps.set(k, fresh);
    }
  }
  if (recentErrorKeys.size > 500) {
    for (const [k, ts] of recentErrorKeys.entries()) {
      if (now - ts >= DEDUP_WINDOW_MS) recentErrorKeys.delete(k);
    }
  }

  const history = (ipRequestTimestamps.get(ip) ?? []).filter(
    (ts) => now - ts < RATE_WINDOW_MS,
  );
  if (history.length >= MAX_REQUESTS_PER_WINDOW) {
    return false;
  }

  if (dedupKey) {
    const prev = recentErrorKeys.get(dedupKey);
    if (prev !== undefined && now - prev < DEDUP_WINDOW_MS) {
      return false;
    }
    recentErrorKeys.set(dedupKey, now);
  }

  history.push(now);
  ipRequestTimestamps.set(ip, history);
  return true;
}

function formatArgentinaDateTime(now = new Date()): string {
  try {
    return new Intl.DateTimeFormat("es-AR", {
      timeZone: "America/Argentina/Buenos_Aires",
      day: "2-digit",
      month: "2-digit",
      year: "numeric",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
      hour12: false,
    }).format(now);
  } catch {
    const argMillis = now.getTime() - 3 * 60 * 60 * 1000;
    return `${new Date(argMillis).toISOString().replace("T", " ").slice(0, 19)} ART`;
  }
}

function normalizePlanName(raw: unknown): string {
  const s = sanitizeText(raw, 20);
  if (ALLOWED_PLANS.has(s)) return s;
  const lower = s.toLowerCase();
  if (lower.includes("pro")) return "Pro";
  if (lower.includes("básic") || lower.includes("basic")) return "Básico";
  return "Gratis";
}

function buildCodeBlock(content: string): string {
  const safe = content.replace(/```/g, "'''").trim();
  if (!safe) return "Sin detalle adicional.";
  const maxInner = MAX_TECHNICAL_DETAIL_CHARS - 8; // reserve ```\n...\n```
  const clipped = safe.length > maxInner
    ? `${safe.slice(0, maxInner - 3)}...`
    : safe;
  return `\`\`\`\n${clipped}\n\`\`\``;
}

interface ReportPayload {
  kind?: unknown;
  error_code?: unknown;
  short_title?: unknown;
  reason?: unknown;
  summary?: unknown;
  module?: unknown;
  action?: unknown;
  technical_detail?: unknown;
  app_version?: unknown;
  device_model?: unknown;
  android_version?: unknown;
  user_id_short?: unknown;
  plan_name?: unknown;
  recent_errors?: unknown;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Método no permitido." }, 405);
  }

  const webhookUrl = Deno.env.get("DISCORD_WEBHOOK_URL")?.trim() ?? "";
  if (!webhookUrl) {
    console.error("Missing DISCORD_WEBHOOK_URL secret in Supabase.");
    return jsonResponse(
      { error: "Servicio de reportes temporalmente no disponible." },
      503,
    );
  }

  // Require a valid Karrito client apikey or a verified user Bearer JWT so
  // unauthenticated Karrito clients (pre-login) can report errors while random
  // internet scanners cannot spam the webhook.
  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const supabaseAnonKey = (Deno.env.get("SUPABASE_ANON_KEY") ?? "").trim();
  const supabasePublishableKey = (
    Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? ""
  ).trim();
  // Legacy public anon key for project jblsngzlpstojzwsdchb (not a secret;
  // matches Karrito's published SupabaseConfig.supabaseAnonKey).
  const karritoPublicAnonKey =
    "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9." +
    "eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImpibHNuZ3pscHN0b2p6d3NkY2hiIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTQ4NDM2MjIsImV4cCI6MjExMDQxOTYyMn0." +
    "5ZjeElsUz12OiNRD6C2p0zOQKUMiYDTBAcxWwg5mVmc";
  const providedApiKey = req.headers.get("apikey")?.trim() ?? "";
  const authHeader = req.headers.get("Authorization")?.trim() ?? "";

  const validApiKeys = new Set<string>(
    [supabaseAnonKey, supabasePublishableKey, karritoPublicAnonKey].filter(
      Boolean,
    ),
  );
  const hasValidApiKey = providedApiKey.length > 0 &&
    validApiKeys.has(providedApiKey);
  const hasBearer = authHeader.toLowerCase().startsWith("bearer ") &&
    authHeader.length > 20;
  const bearerToken = hasBearer ? authHeader.slice(7).trim() : "";

  let verifiedUserId: string | null = null;
  if (
    hasBearer &&
    bearerToken &&
    !validApiKeys.has(bearerToken) &&
    supabaseUrl &&
    (supabaseAnonKey || supabasePublishableKey || karritoPublicAnonKey)
  ) {
    try {
      const userClient = createClient(
        supabaseUrl,
        supabaseAnonKey || supabasePublishableKey || karritoPublicAnonKey,
        {
          global: { headers: { Authorization: authHeader } },
          auth: { persistSession: false, autoRefreshToken: false },
        },
      );
      const { data } = await userClient.auth.getUser(bearerToken);
      if (data?.user?.id) {
        verifiedUserId = data.user.id;
      }
    } catch {
      // Non-blocking fallback when token expired or anon key was sent as Bearer.
    }
  }

  if (!hasValidApiKey && !verifiedUserId) {
    return jsonResponse({ error: "Solicitud no autorizada." }, 401);
  }

  const contentLength = Number.parseInt(
    req.headers.get("content-length") ?? "",
    10,
  );
  if (Number.isFinite(contentLength) && contentLength > MAX_PAYLOAD_BYTES) {
    return jsonResponse({ error: "El reporte supera el tamaño máximo." }, 413);
  }

  let rawBody = "";
  try {
    rawBody = await req.text();
  } catch {
    return jsonResponse({ error: "No pudimos leer el reporte." }, 400);
  }

  if (new TextEncoder().encode(rawBody).length > MAX_PAYLOAD_BYTES) {
    return jsonResponse({ error: "El reporte supera el tamaño máximo." }, 413);
  }

  let payload: ReportPayload;
  try {
    payload = JSON.parse(rawBody) as ReportPayload;
  } catch {
    return jsonResponse({ error: "Formato JSON inválido." }, 400);
  }

  if (!payload || typeof payload !== "object") {
    return jsonResponse({ error: "Estructura de reporte inválida." }, 400);
  }

  const kind = payload.kind === "support"
    ? "support"
    : payload.kind === "error"
    ? "error"
    : null;
  if (!kind) {
    return jsonResponse({ error: "Tipo de reporte inválido." }, 400);
  }

  const rawCode = sanitizeText(payload.error_code, 20).toUpperCase();
  const validCode = ERROR_CODE_REGEX.test(rawCode) ? rawCode : "";

  if (kind === "error" && !validCode) {
    return jsonResponse({ error: "Código de error inválido." }, 400);
  }

  const reason = sanitizeText(payload.reason, 80);
  if (kind === "support" && !ALLOWED_SUPPORT_REASONS.has(reason)) {
    return jsonResponse({ error: "Motivo de soporte inválido." }, 400);
  }

  const summary = sanitizeText(payload.summary, 500);
  if (kind === "support" && summary.length < 3) {
    return jsonResponse({ error: "Falta la descripción del reporte." }, 400);
  }

  const clientIp = getClientIp(req);
  const dedupKey = kind === "error" ? `${clientIp}::${validCode}` : null;
  if (!checkRateLimit(clientIp, dedupKey)) {
    return jsonResponse(
      { ok: true, deduplicated: true },
      202,
    );
  }

  // Resolve short user ID from verified JWT when present, falling back cleanly
  // to the client-provided short ID or "Sin sesión".
  const resolvedUserShort = verifiedUserId
    ? verifiedUserId.slice(0, 8)
    : (sanitizeText(payload.user_id_short, 24) || "Sin sesión");

  const moduleName = sanitizeText(payload.module, 40) ||
    (kind === "support" ? "Soporte" : "Sistema");
  const shortTitle = sanitizeText(payload.short_title, 120) ||
    "Inconveniente reportado";
  const appVersion = sanitizeText(payload.app_version, 32) || "Desconocida";
  const deviceModel = sanitizeText(payload.device_model, 64) ||
    "Dispositivo Android";
  const androidVersion = sanitizeText(payload.android_version, 40) || "Android";
  const planName = normalizePlanName(payload.plan_name);
  const argentinaTimestamp = formatArgentinaDateTime();

  let technicalDetail = sanitizeText(
    payload.technical_detail,
    MAX_TECHNICAL_DETAIL_CHARS,
  );
  if (!technicalDetail && summary) {
    technicalDetail = summary;
  }

  // If support ticket includes structured recent_errors and technical_detail
  // didn't already embed them, append a compact summary inside the 1000-char cap.
  if (
    kind === "support" &&
    Array.isArray(payload.recent_errors) &&
    payload.recent_errors.length > 0 &&
    !technicalDetail.includes("Últimos errores")
  ) {
    const extraLines: string[] = [];
    for (const rawItem of payload.recent_errors.slice(0, 5)) {
      if (!rawItem || typeof rawItem !== "object") continue;
      const item = rawItem as Record<string, unknown>;
      const c = sanitizeText(item.code, 20);
      const act = sanitizeText(item.action, 40);
      const det = sanitizeText(item.technical_detail, 120).replace(/\n/g, " ");
      if (c) extraLines.push(`• [${c}] ${act}: ${det}`);
    }
    if (extraLines.length > 0) {
      technicalDetail = sanitizeText(
        `${technicalDetail}\n\nÚltimos errores locales:\n${extraLines.join("\n")}`,
        MAX_TECHNICAL_DETAIL_CHARS,
      );
    }
  }

  const embedTitle = kind === "support"
    ? `[SOPORTE] ${reason}`
    : `[${validCode}] ${shortTitle}`;

  const embedDescription = kind === "support"
    ? (validCode
      ? `Reporte enviado desde la pantalla de Soporte asociado al código **${validCode}**.`
      : "Reporte enviado por un usuario desde la pantalla de Soporte de Karrito.")
    : (summary || "Se registró un fallo automático en la aplicación móvil.");

  const fields: Array<{ name: string; value: string; inline: boolean }> = [
    { name: "Módulo afectado", value: moduleName, inline: true },
    { name: "Versión de Karrito", value: appVersion, inline: true },
    { name: "Plan activo", value: planName, inline: true },
    {
      name: "Dispositivo",
      value: `${deviceModel} · ${androidVersion}`,
      inline: true,
    },
    { name: "Usuario", value: resolvedUserShort, inline: true },
    { name: "Fecha y hora (AR)", value: argentinaTimestamp, inline: true },
  ];

  if (kind === "support" && validCode) {
    fields.push({
      name: "Código de error",
      value: validCode,
      inline: true,
    });
  } else if (kind === "error") {
    const actionName = sanitizeText(payload.action, 60);
    if (actionName) {
      fields.push({ name: "Acción", value: actionName, inline: true });
    }
  }

  fields.push({
    name: kind === "support"
      ? "Descripción y detalle técnico"
      : "Detalle técnico",
    value: buildCodeBlock(technicalDetail),
    inline: false,
  });

  const discordBody = {
    username: "Karrito Monitor",
    allowed_mentions: { parse: [] as string[] },
    embeds: [
      {
        title: embedTitle.slice(0, 250),
        description: embedDescription.slice(0, 1000),
        color: kind === "support" ? COLOR_SUPPORT_BLUE : COLOR_ERROR_RED,
        fields,
        footer: {
          text: "Karrito Android · Reporte automático",
        },
      },
    ],
  };

  try {
    const discordRes = await fetch(webhookUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(discordBody),
    });

    if (!discordRes.ok) {
      console.error(
        `Discord webhook failed with HTTP ${discordRes.status}`,
      );
      return jsonResponse(
        { error: "No pudimos entregar el reporte en este momento." },
        502,
      );
    }

    return jsonResponse({ ok: true });
  } catch (err) {
    console.error("Discord webhook request error:", err);
    return jsonResponse(
      { error: "No pudimos entregar el reporte en este momento." },
      502,
    );
  }
});
