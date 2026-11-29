"use client";

import * as React from "react";
import { CheckCircle2Icon, RotateCcwIcon, SaveIcon } from "lucide-react";
import { toast } from "sonner";
import { saveAppConfigAction } from "@/app/actions/admin-actions";
import {
  APP_CONFIG_FIELDS,
  PLAN_TIERS,
  formatDateAR,
  formatNumberAR,
  type AppConfigKey,
} from "@/lib/constants/karrito";
import type { AppConfigRow, PlanTier } from "@/lib/types/database";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardFooter,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import {
  Field,
  FieldDescription,
  FieldLabel,
} from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Separator } from "@/components/ui/separator";
import { Spinner } from "@/components/ui/spinner";

interface ConfigSectionProps {
  configRows: AppConfigRow[];
  onDataChanged: () => void;
}

const PLAN_GROUPS: Array<{
  tier: PlanTier;
  title: string;
  priceLabel: string;
  dailyKey: AppConfigKey;
  charsKey: AppConfigKey;
}> = [
  {
    tier: "free",
    title: "Plan Gratis",
    priceLabel: PLAN_TIERS.free.priceLabel,
    dailyKey: "free_daily_ai_limit",
    charsKey: "free_max_ai_chars",
  },
  {
    tier: "basic_2usd",
    title: "Plan Básico",
    priceLabel: PLAN_TIERS.basic_2usd.priceLabel,
    dailyKey: "basic_daily_ai_limit",
    charsKey: "basic_max_ai_chars",
  },
  {
    tier: "pro_3usd",
    title: "Plan Pro",
    priceLabel: PLAN_TIERS.pro_3usd.priceLabel,
    dailyKey: "pro_daily_ai_limit",
    charsKey: "pro_max_ai_chars",
  },
];

const LIST_LIMIT_FIELDS = APP_CONFIG_FIELDS.filter(
  (field) => field.group === "list_limits",
);

const FIELD_BY_KEY = Object.fromEntries(
  APP_CONFIG_FIELDS.map((field) => [field.key, field]),
) as Record<AppConfigKey, (typeof APP_CONFIG_FIELDS)[number]>;

const POSITIVE_INT_REGEX = /^\d+$/;

function buildConfigMap(rows: AppConfigRow[]): Record<AppConfigKey, string> {
  const rowMap = new Map(rows.map((row) => [row.key, row.value]));
  const result = {} as Record<AppConfigKey, string>;
  for (const field of APP_CONFIG_FIELDS) {
    result[field.key] = rowMap.get(field.key) ?? String(field.defaultValue);
  }
  return result;
}

export function ConfigSection({
  configRows,
  onDataChanged,
}: ConfigSectionProps) {
  const [savedRows, setSavedRows] = React.useState<AppConfigRow[]>(configRows);
  const [prevConfigRows, setPrevConfigRows] =
    React.useState<AppConfigRow[]>(configRows);
  const [draftOverrides, setDraftOverrides] = React.useState<
    Partial<Record<AppConfigKey, string>>
  >({});
  const [isSaving, setIsSaving] = React.useState(false);
  const [saveMessage, setSaveMessage] = React.useState<string | null>(null);
  const [errorMessage, setErrorMessage] = React.useState<string | null>(null);

  if (configRows !== prevConfigRows) {
    setPrevConfigRows(configRows);
    setSavedRows(configRows);
  }

  const savedValues = React.useMemo(
    () => buildConfigMap(savedRows),
    [savedRows],
  );

  const currentValues = React.useMemo(() => {
    const merged = {} as Record<AppConfigKey, string>;
    for (const field of APP_CONFIG_FIELDS) {
      merged[field.key] = draftOverrides[field.key] ?? savedValues[field.key];
    }
    return merged;
  }, [draftOverrides, savedValues]);

  const isDirty = APP_CONFIG_FIELDS.some(
    (field) => currentValues[field.key] !== savedValues[field.key],
  );

  const lastUpdated = React.useMemo(() => {
    let latest = "";
    for (const row of savedRows) {
      if (row.updated_at && row.updated_at > latest) {
        latest = row.updated_at;
      }
    }
    return latest;
  }, [savedRows]);

  const handleFieldChange = (key: AppConfigKey, value: string) => {
    setSaveMessage(null);
    setErrorMessage(null);
    setDraftOverrides((prev) => ({ ...prev, [key]: value }));
  };

  const handleReset = () => {
    setDraftOverrides({});
    setSaveMessage(null);
    setErrorMessage(null);
  };

  const handleSubmit = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setSaveMessage(null);
    setErrorMessage(null);

    const numericValues = {} as Record<AppConfigKey, number>;
    for (const field of APP_CONFIG_FIELDS) {
      const trimmed = currentValues[field.key].trim();
      if (!POSITIVE_INT_REGEX.test(trimmed)) {
        setErrorMessage(
          `Ingresá un número entero positivo (sin comas ni signos) en «${field.label}».`,
        );
        return;
      }
      const parsed = Number.parseInt(trimmed, 10);
      if (
        !Number.isInteger(parsed) ||
        parsed < field.min ||
        parsed > field.max
      ) {
        setErrorMessage(
          `El valor de «${field.label}» tiene que ser un entero entre ${formatNumberAR(field.min)} y ${formatNumberAR(field.max)}.`,
        );
        return;
      }
      numericValues[field.key] = parsed;
    }

    setIsSaving(true);
    try {
      const result = await saveAppConfigAction(numericValues);
      if (!result.ok || !result.data) {
        setErrorMessage(result.message);
        toast.error(result.message);
        return;
      }

      setSavedRows(result.data);
      setDraftOverrides({});
      setSaveMessage(result.message);
      toast.success(result.message);
      onDataChanged();
    } catch {
      const msg =
        "No pudimos guardar la configuración por un error de conexión. Probá de nuevo.";
      setErrorMessage(msg);
      toast.error(msg);
    } finally {
      setIsSaving(false);
    }
  };

  return (
    <section
      aria-label="Control remoto de configuración"
      className="flex flex-col gap-5"
    >
      <Card className="karrito-card-elevation max-w-5xl rounded-3xl border border-border bg-card">
        <CardHeader>
          <CardTitle className="text-lg font-semibold">
            Control remoto de configuración
          </CardTitle>
          <CardDescription>
            Ajustá los armados diarios disponibles, el tope de caracteres por
            consulta y las listas activas de cada plan en{" "}
            <code className="font-mono text-xs">karrito.app_config</code>. Los
            cambios impactan en la app y en el servidor sin compilar una nueva
            versión.
            {lastUpdated
              ? ` Última actualización: ${formatDateAR(lastUpdated)}.`
              : ""}
          </CardDescription>
        </CardHeader>

        <form onSubmit={handleSubmit}>
          <CardContent className="flex flex-col gap-6">
            {errorMessage && (
              <Alert variant="destructive">
                <AlertTitle>No pudimos guardar los cambios</AlertTitle>
                <AlertDescription>{errorMessage}</AlertDescription>
              </Alert>
            )}

            {saveMessage && (
              <Alert className="border-success/40 bg-success/10 text-foreground">
                <CheckCircle2Icon className="size-4 text-success" />
                <AlertTitle>Cambios aplicados</AlertTitle>
                <AlertDescription>{saveMessage}</AlertDescription>
              </Alert>
            )}

            {/* Bloque 1: Armados diarios (X/Y) y caracteres por consulta por plan */}
            <div className="flex flex-col gap-3">
              <div className="flex flex-col gap-0.5">
                <h3 className="text-sm font-bold text-foreground">
                  Armados diarios y caracteres por consulta
                </h3>
                <p className="text-xs text-muted-foreground">
                  Define el indicador «X/Y disponibles» y el largo máximo del
                  texto por envío para cada plan (tope de servidor: 4.000
                  caracteres).
                </p>
              </div>

              <div className="grid grid-cols-1 gap-4 lg:grid-cols-3">
                {PLAN_GROUPS.map((plan) => {
                  const dailyField = FIELD_BY_KEY[plan.dailyKey];
                  const charsField = FIELD_BY_KEY[plan.charsKey];
                  const previewDaily = currentValues[plan.dailyKey].trim() || "0";
                  const previewChars = currentValues[plan.charsKey].trim() || "0";

                  return (
                    <div
                      key={plan.tier}
                      className="flex flex-col gap-4 rounded-2xl border border-border bg-field/45 p-4"
                    >
                      <div className="flex items-center justify-between gap-2">
                        <span className="font-heading text-sm font-bold text-foreground">
                          {plan.title}
                        </span>
                        <Badge
                          variant={
                            plan.tier === "pro_3usd" ? "default" : "secondary"
                          }
                          className="tabular-nums"
                        >
                          {plan.priceLabel}
                        </Badge>
                      </div>

                      <Field>
                        <FieldLabel htmlFor={`cfg-${dailyField.key}`}>
                          {dailyField.shortLabel}
                        </FieldLabel>
                        <Input
                          id={`cfg-${dailyField.key}`}
                          type="number"
                          inputMode="numeric"
                          min={dailyField.min}
                          max={dailyField.max}
                          step={1}
                          required
                          value={currentValues[dailyField.key]}
                          onChange={(event) =>
                            handleFieldChange(
                              dailyField.key,
                              event.target.value,
                            )
                          }
                        />
                        <FieldDescription className="font-mono text-[11px]">
                          Clave: {dailyField.key}
                        </FieldDescription>
                      </Field>

                      <Field>
                        <FieldLabel htmlFor={`cfg-${charsField.key}`}>
                          {charsField.shortLabel}
                        </FieldLabel>
                        <Input
                          id={`cfg-${charsField.key}`}
                          type="number"
                          inputMode="numeric"
                          min={charsField.min}
                          max={charsField.max}
                          step={1}
                          required
                          value={currentValues[charsField.key]}
                          onChange={(event) =>
                            handleFieldChange(
                              charsField.key,
                              event.target.value,
                            )
                          }
                        />
                        <FieldDescription className="font-mono text-[11px]">
                          Clave: {charsField.key}
                        </FieldDescription>
                      </Field>

                      <div className="mt-auto rounded-xl border border-border/80 bg-card px-3 py-2 text-xs text-muted-foreground tabular-nums">
                        En la app:{" "}
                        <strong className="font-semibold text-foreground">
                          {previewDaily}/{previewDaily} disponibles
                        </strong>{" "}
                        · 0/{previewChars}
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>

            <Separator />

            {/* Bloque 2: Listas activas por plan */}
            <div className="flex flex-col gap-3">
              <div className="flex flex-col gap-0.5">
                <h3 className="text-sm font-bold text-foreground">
                  Listas activas simultáneas por plan
                </h3>
                <p className="text-xs text-muted-foreground">
                  Cantidad máxima de listas propias que cada usuario puede tener
                  creadas al mismo tiempo.
                </p>
              </div>

              <div className="grid grid-cols-1 gap-4 md:grid-cols-3">
                {LIST_LIMIT_FIELDS.map((field) => (
                  <Field key={field.key}>
                    <FieldLabel htmlFor={`cfg-${field.key}`}>
                      {field.label}
                    </FieldLabel>
                    <Input
                      id={`cfg-${field.key}`}
                      type="number"
                      inputMode="numeric"
                      min={field.min}
                      max={field.max}
                      step={1}
                      required
                      value={currentValues[field.key]}
                      onChange={(event) =>
                        handleFieldChange(field.key, event.target.value)
                      }
                    />
                    <FieldDescription className="font-mono text-[11px]">
                      Clave: {field.key}
                    </FieldDescription>
                  </Field>
                ))}
              </div>
            </div>
          </CardContent>

          <CardFooter className="mt-6 flex flex-wrap items-center justify-between gap-3 border-t border-border pt-4">
            <Button
              type="button"
              variant="outline"
              disabled={!isDirty || isSaving}
              onClick={handleReset}
              className="min-h-[44px] rounded-full px-5"
            >
              <RotateCcwIcon data-icon="inline-start" />
              Descartar cambios
            </Button>

            <Button
              type="submit"
              disabled={!isDirty || isSaving}
              className="min-h-[44px] rounded-full px-6"
            >
              {isSaving ? (
                <>
                  <Spinner data-icon="inline-start" />
                  Guardando...
                </>
              ) : (
                <>
                  <SaveIcon data-icon="inline-start" />
                  Guardar configuración
                </>
              )}
            </Button>
          </CardFooter>
        </form>
      </Card>
    </section>
  );
}
