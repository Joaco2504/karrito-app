"use client";

import * as React from "react";
import {
  CheckIcon,
  ChevronLeftIcon,
  ChevronRightIcon,
  CopyIcon,
  ShieldCheckIcon,
  Trash2Icon,
  UserCheckIcon,
  UserMinusIcon,
  UserRoundIcon,
  UsersIcon,
  XIcon,
} from "lucide-react";
import { toast } from "sonner";
import {
  countInactiveAnonymousUsersAction,
  deleteAnonymousUserAction,
  fetchUsersPageAction,
  purgeInactiveAnonymousUsersAction,
  toggleUserBannedAction,
  updateUserPlanAction,
} from "@/app/actions/admin-actions";
import {
  PLAN_TIERS,
  USER_CITIES,
  formatDateAR,
  formatNumberAR,
} from "@/lib/constants/karrito";
import type {
  AccountTypeFilter,
  PlanTier,
  UserProfileRow,
} from "@/lib/types/database";
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import {
  Empty,
  EmptyContent,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
} from "@/components/ui/empty";
import { Field, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import {
  Select,
  SelectContent,
  SelectGroup,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Spinner } from "@/components/ui/spinner";
import { Switch } from "@/components/ui/switch";
import {
  Table,
  TableBody,
  TableCaption,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";

const ACCOUNT_TYPE_FILTER_ITEMS: Array<{
  label: string;
  value: AccountTypeFilter;
}> = [
  { label: "Todas las cuentas", value: "__all__" },
  { label: "Vinculadas con Google", value: "google" },
  { label: "Solo anónimas", value: "anonymous" },
];

const PLAN_FILTER_ITEMS = [
  { label: "Todos los planes", value: "__all__" },
  { label: PLAN_TIERS.free.label, value: "free" },
  { label: PLAN_TIERS.basic_2usd.label, value: "basic_2usd" },
  { label: PLAN_TIERS.pro_3usd.label, value: "pro_3usd" },
];

const USER_PLAN_ITEMS: Array<{ label: string; value: PlanTier }> = [
  { label: PLAN_TIERS.free.shortLabel, value: "free" },
  { label: PLAN_TIERS.basic_2usd.shortLabel, value: "basic_2usd" },
  { label: PLAN_TIERS.pro_3usd.shortLabel, value: "pro_3usd" },
];

const PURGE_PRESET_ITEMS = [
  {
    value: "7d_plus_orphans",
    label: "Inactivas hace 7+ días y huérfanas vacías (recomendado)",
    inactiveDays: 7,
    includeEmptyOrphans: true,
  },
  {
    value: "1d_plus_orphans",
    label: "Inactivas hace 24+ horas y huérfanas vacías",
    inactiveDays: 1,
    includeEmptyOrphans: true,
  },
  {
    value: "30d_plus_orphans",
    label: "Inactivas hace 30+ días y huérfanas vacías",
    inactiveDays: 30,
    includeEmptyOrphans: true,
  },
  {
    value: "only_empty_orphans",
    label: "Solo huérfanas vacías (sin ítems ni usos)",
    inactiveDays: 3650,
    includeEmptyOrphans: true,
  },
] as const;

type PurgePresetValue = (typeof PURGE_PRESET_ITEMS)[number]["value"];

const PAGE_SIZE = 50;

function isGoogleAccount(user: UserProfileRow): boolean {
  return Boolean(user.email && user.email.trim().length > 0);
}

interface UsersSectionProps {
  users: UserProfileRow[];
  totalCount: number;
  googleUsersCount: number;
  anonymousUsersCount: number;
  todayArgentinaISO: string;
  currentAdminUserId: string;
  onDataChanged: () => void;
}

export function UsersSection({
  users: initialUsers,
  totalCount: initialTotalCount,
  googleUsersCount,
  anonymousUsersCount,
  todayArgentinaISO,
  currentAdminUserId,
  onDataChanged,
}: UsersSectionProps) {
  const [prevInitialUsers, setPrevInitialUsers] =
    React.useState<UserProfileRow[]>(initialUsers);
  const [users, setUsers] = React.useState<UserProfileRow[]>(initialUsers);
  const [totalCount, setTotalCount] = React.useState<number>(initialTotalCount);
  const [page, setPage] = React.useState<number>(1);
  const [isLoadingPage, setIsLoadingPage] = React.useState<boolean>(false);

  const [searchQuery, setSearchQuery] = React.useState("");
  const [accountTypeFilter, setAccountTypeFilter] =
    React.useState<AccountTypeFilter>("__all__");
  const [planFilter, setPlanFilter] = React.useState<string>("__all__");
  const [cityFilter, setCityFilter] = React.useState<string>("__all__");
  const [busyUserId, setBusyUserId] = React.useState<string | null>(null);
  const [copiedId, setCopiedId] = React.useState<string | null>(null);

  const [deletingUser, setDeletingUser] = React.useState<UserProfileRow | null>(
    null,
  );
  const [isDeletingSingle, setIsDeletingSingle] = React.useState(false);

  const [purgeDialogOpen, setPurgeDialogOpen] = React.useState(false);
  const [purgePreset, setPurgePreset] =
    React.useState<PurgePresetValue>("7d_plus_orphans");
  const [purgePreviewCount, setPurgePreviewCount] = React.useState<
    number | null
  >(null);
  const [isLoadingPurgeCount, setIsLoadingPurgeCount] = React.useState(false);
  const [isPurging, setIsPurging] = React.useState(false);

  if (initialUsers !== prevInitialUsers) {
    setPrevInitialUsers(initialUsers);
    if (
      accountTypeFilter === "__all__" &&
      planFilter === "__all__" &&
      cityFilter === "__all__" &&
      searchQuery.trim() === "" &&
      page === 1
    ) {
      setUsers(initialUsers);
      setTotalCount(initialTotalCount);
    }
  }

  const loadPage = React.useCallback(
    async (
      targetPage: number,
      nextSearch: string,
      nextPlan: string,
      nextCity: string,
      nextAccountType: AccountTypeFilter,
    ) => {
      setIsLoadingPage(true);
      const result = await fetchUsersPageAction({
        page: targetPage,
        search: nextSearch,
        plan: nextPlan,
        city: nextCity,
        accountType: nextAccountType,
      });
      setIsLoadingPage(false);
      if (!result.ok || !result.data) {
        toast.error(result.message);
        return;
      }
      setUsers(result.data.rows);
      setTotalCount(result.data.totalCount);
      setPage(result.data.page);
    },
    [],
  );

  const loadPurgePreview = React.useCallback(
    async (presetValue: PurgePresetValue) => {
      const preset =
        PURGE_PRESET_ITEMS.find((item) => item.value === presetValue) ??
        PURGE_PRESET_ITEMS[0];
      setIsLoadingPurgeCount(true);
      const result = await countInactiveAnonymousUsersAction({
        inactiveDays: preset.inactiveDays,
        includeEmptyOrphans: preset.includeEmptyOrphans,
      });
      setIsLoadingPurgeCount(false);
      if (!result.ok || !result.data) {
        setPurgePreviewCount(null);
        toast.error(result.message);
        return;
      }
      setPurgePreviewCount(result.data.count);
    },
    [],
  );

  const handleOpenPurgeDialog = () => {
    setPurgeDialogOpen(true);
    void loadPurgePreview(purgePreset);
  };

  const cityFilterItems = React.useMemo(() => {
    const citySet = new Set<string>(USER_CITIES);
    for (const user of users) {
      if (user.city && user.city.trim()) {
        citySet.add(user.city.trim());
      }
    }
    return [
      { label: "Todas las localidades", value: "__all__" },
      ...Array.from(citySet).map((city) => ({ label: city, value: city })),
    ];
  }, [users]);

  const filteredUsers = React.useMemo(() => {
    const query = searchQuery.trim().toLowerCase();
    return users.filter((user) => {
      const linked = isGoogleAccount(user);
      if (accountTypeFilter === "google" && !linked) {
        return false;
      }
      if (accountTypeFilter === "anonymous" && linked) {
        return false;
      }
      if (planFilter !== "__all__" && user.plan_tier !== planFilter) {
        return false;
      }
      if (cityFilter !== "__all__" && user.city !== cityFilter) {
        return false;
      }
      if (query) {
        const emailMatch = (user.email ?? "").toLowerCase().includes(query);
        const nameMatch = (user.display_name ?? "")
          .toLowerCase()
          .includes(query);
        const idMatch = user.id.toLowerCase().includes(query);
        return emailMatch || nameMatch || idMatch;
      }
      return true;
    });
  }, [users, searchQuery, accountTypeFilter, planFilter, cityFilter]);

  const totalPages = Math.max(1, Math.ceil(totalCount / PAGE_SIZE));

  const hasActiveFilters =
    searchQuery.trim() !== "" ||
    accountTypeFilter !== "__all__" ||
    planFilter !== "__all__" ||
    cityFilter !== "__all__";

  const handleResetFilters = () => {
    setSearchQuery("");
    setAccountTypeFilter("__all__");
    setPlanFilter("__all__");
    setCityFilter("__all__");
    void loadPage(1, "", "__all__", "__all__", "__all__");
  };

  const handlePlanChange = async (user: UserProfileRow, nextPlan: PlanTier) => {
    if (user.plan_tier === nextPlan) return;
    setBusyUserId(user.id);
    setUsers((prev) =>
      prev.map((item) =>
        item.id === user.id ? { ...item, plan_tier: nextPlan } : item,
      ),
    );

    const result = await updateUserPlanAction(user.id, nextPlan);
    setBusyUserId(null);

    if (!result.ok || !result.data) {
      setUsers((prev) =>
        prev.map((item) =>
          item.id === user.id ? { ...item, plan_tier: user.plan_tier } : item,
        ),
      );
      toast.error(result.message);
      return;
    }

    setUsers((prev) =>
      prev.map((item) => (item.id === user.id ? result.data! : item)),
    );
    toast.success(
      `Plan cambiado a ${PLAN_TIERS[nextPlan].shortLabel} para ${user.email ?? user.display_name?.trim() ?? "cuenta anónima"}.`,
    );
    onDataChanged();
  };

  const handleToggleEnabled = async (
    user: UserProfileRow,
    nextEnabled: boolean,
  ) => {
    const nextBanned = !nextEnabled;
    setBusyUserId(user.id);
    setUsers((prev) =>
      prev.map((item) =>
        item.id === user.id ? { ...item, is_banned: nextBanned } : item,
      ),
    );

    const result = await toggleUserBannedAction(user.id, nextBanned);
    setBusyUserId(null);

    if (!result.ok || !result.data) {
      setUsers((prev) =>
        prev.map((item) =>
          item.id === user.id ? { ...item, is_banned: user.is_banned } : item,
        ),
      );
      toast.error(result.message);
      return;
    }

    setUsers((prev) =>
      prev.map((item) => (item.id === user.id ? result.data! : item)),
    );
    toast.success(result.message);
    onDataChanged();
  };

  const handleConfirmDeleteSingle = async () => {
    if (!deletingUser) return;
    setIsDeletingSingle(true);
    const result = await deleteAnonymousUserAction(deletingUser.id);
    setIsDeletingSingle(false);

    if (!result.ok) {
      toast.error(result.message);
      return;
    }

    const removedId = deletingUser.id;
    setDeletingUser(null);
    setUsers((prev) => prev.filter((item) => item.id !== removedId));
    setTotalCount((prev) => Math.max(0, prev - 1));
    toast.success(result.message);
    onDataChanged();
  };

  const handleConfirmPurgeInactive = async () => {
    const preset =
      PURGE_PRESET_ITEMS.find((item) => item.value === purgePreset) ??
      PURGE_PRESET_ITEMS[0];
    setIsPurging(true);
    const result = await purgeInactiveAnonymousUsersAction({
      inactiveDays: preset.inactiveDays,
      includeEmptyOrphans: preset.includeEmptyOrphans,
    });
    setIsPurging(false);

    if (!result.ok || !result.data) {
      toast.error(result.message);
      return;
    }

    setPurgeDialogOpen(false);
    setPurgePreviewCount(null);
    toast.success(result.message);
    await loadPage(1, searchQuery, planFilter, cityFilter, accountTypeFilter);
    onDataChanged();
  };

  const handleCopyUuid = async (uuid: string) => {
    try {
      await navigator.clipboard.writeText(uuid);
      setCopiedId(uuid);
      toast.success("UUID copiado.");
      window.setTimeout(() => {
        setCopiedId((current) => (current === uuid ? null : current));
      }, 1800);
    } catch {
      toast.error("No pudimos copiar el UUID al portapapeles.");
    }
  };

  return (
    <section aria-label="Gestión de usuarios" className="flex flex-col gap-5">
      <Card className="karrito-card-elevation rounded-3xl border border-border bg-card">
        <CardHeader className="flex flex-col gap-4">
          <div className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
            <div className="flex flex-col gap-1.5">
              <div className="flex flex-wrap items-center gap-2">
                <CardTitle className="text-lg font-semibold">
                  Gestión de usuarios
                </CardTitle>
                <Badge
                  variant="outline"
                  className="border-success/35 bg-success/10 text-success tabular-nums"
                >
                  <UserCheckIcon className="mr-1 size-3" aria-hidden="true" />
                  {formatNumberAR(googleUsersCount)} con Google
                </Badge>
                <Badge variant="secondary" className="tabular-nums">
                  <UserRoundIcon className="mr-1 size-3" aria-hidden="true" />
                  {formatNumberAR(anonymousUsersCount)} anónimas
                </Badge>
              </div>
              <CardDescription>
                Filtrá entre cuentas vinculadas con Google y perfiles anónimos
                huérfanos, asigná planes o depurá cuentas anónimas sin uso.
              </CardDescription>
            </div>

            <Button
              type="button"
              variant="outline"
              disabled={anonymousUsersCount === 0 || isPurging}
              onClick={handleOpenPurgeDialog}
              className="min-h-[44px] shrink-0 rounded-full border-destructive/40 px-4 text-destructive hover:bg-destructive/10 hover:text-destructive"
            >
              <UserMinusIcon data-icon="inline-start" />
              Depurar anónimos inactivos
            </Button>
          </div>

          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
            <Field>
              <FieldLabel htmlFor="users-search">
                Buscar por correo, nombre o UUID
              </FieldLabel>
              <Input
                id="users-search"
                type="search"
                value={searchQuery}
                onChange={(event) => setSearchQuery(event.target.value)}
                onKeyDown={(event) => {
                  if (event.key === "Enter") {
                    event.preventDefault();
                    void loadPage(
                      1,
                      searchQuery,
                      planFilter,
                      cityFilter,
                      accountTypeFilter,
                    );
                  }
                }}
                placeholder="Ej: Sofi, nombre@gmail.com o 67056666..."
              />
            </Field>

            <Field>
              <FieldLabel htmlFor="users-account-type-filter">
                Tipo de cuenta
              </FieldLabel>
              <Select
                items={ACCOUNT_TYPE_FILTER_ITEMS}
                value={accountTypeFilter}
                onValueChange={(nextValue) => {
                  if (
                    nextValue === "__all__" ||
                    nextValue === "google" ||
                    nextValue === "anonymous"
                  ) {
                    setAccountTypeFilter(nextValue);
                    void loadPage(
                      1,
                      searchQuery,
                      planFilter,
                      cityFilter,
                      nextValue,
                    );
                  }
                }}
              >
                <SelectTrigger id="users-account-type-filter">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectGroup>
                    {ACCOUNT_TYPE_FILTER_ITEMS.map((item) => (
                      <SelectItem key={item.value} value={item.value}>
                        {item.label}
                      </SelectItem>
                    ))}
                  </SelectGroup>
                </SelectContent>
              </Select>
            </Field>

            <Field>
              <FieldLabel htmlFor="users-plan-filter">Plan</FieldLabel>
              <Select
                items={PLAN_FILTER_ITEMS}
                value={planFilter}
                onValueChange={(nextValue) => {
                  if (nextValue) {
                    setPlanFilter(nextValue);
                    void loadPage(
                      1,
                      searchQuery,
                      nextValue,
                      cityFilter,
                      accountTypeFilter,
                    );
                  }
                }}
              >
                <SelectTrigger id="users-plan-filter">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectGroup>
                    {PLAN_FILTER_ITEMS.map((item) => (
                      <SelectItem key={item.value} value={item.value}>
                        {item.label}
                      </SelectItem>
                    ))}
                  </SelectGroup>
                </SelectContent>
              </Select>
            </Field>

            <Field>
              <FieldLabel htmlFor="users-city-filter">Localidad</FieldLabel>
              <Select
                items={cityFilterItems}
                value={cityFilter}
                onValueChange={(nextValue) => {
                  if (nextValue) {
                    setCityFilter(nextValue);
                    void loadPage(
                      1,
                      searchQuery,
                      planFilter,
                      nextValue,
                      accountTypeFilter,
                    );
                  }
                }}
              >
                <SelectTrigger id="users-city-filter">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectGroup>
                    {cityFilterItems.map((item) => (
                      <SelectItem key={item.value} value={item.value}>
                        {item.label}
                      </SelectItem>
                    ))}
                  </SelectGroup>
                </SelectContent>
              </Select>
            </Field>
          </div>

          {hasActiveFilters && (
            <div className="flex flex-wrap items-center justify-between gap-2 text-xs text-muted-foreground">
              <span>
                Mostrando {formatNumberAR(filteredUsers.length)} de{" "}
                {formatNumberAR(totalCount)} cuentas que coinciden con el
                filtro.
              </span>
              <Button
                type="button"
                variant="ghost"
                size="sm"
                onClick={handleResetFilters}
                className="rounded-full"
              >
                <XIcon data-icon="inline-start" />
                Limpiar filtros
              </Button>
            </div>
          )}
        </CardHeader>

        <CardContent>
          {filteredUsers.length === 0 ? (
            <Empty className="rounded-xl border border-dashed border-border py-10">
              <EmptyHeader>
                <EmptyMedia variant="icon">
                  <UsersIcon className="size-5" />
                </EmptyMedia>
                <EmptyTitle>No encontramos cuentas con esos filtros</EmptyTitle>
                <EmptyDescription>
                  Probá borrar el texto de búsqueda o cambiar el tipo de cuenta,
                  plan o localidad.
                </EmptyDescription>
              </EmptyHeader>
              {hasActiveFilters && (
                <EmptyContent>
                  <Button
                    type="button"
                    variant="outline"
                    onClick={handleResetFilters}
                    className="rounded-full"
                  >
                    Limpiar filtros
                  </Button>
                </EmptyContent>
              )}
            </Empty>
          ) : (
            <Table wrapperLabel="Tabla de cuentas registradas en Karrito">
              <TableCaption>
                Página {formatNumberAR(page)} de {formatNumberAR(totalPages)} ·
                Mostrando {formatNumberAR(filteredUsers.length)} de{" "}
                {formatNumberAR(totalCount)} cuentas en karrito.users_profile.
              </TableCaption>
              <TableHeader>
                <TableRow>
                  <TableHead>Cuenta y UUID</TableHead>
                  <TableHead>Localidad</TableHead>
                  <TableHead className="text-right">Armados hoy</TableHead>
                  <TableHead>Plan asignado</TableHead>
                  <TableHead>Acceso</TableHead>
                  <TableHead className="text-right">Acciones</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {filteredUsers.map((user) => {
                  const usedToday =
                    user.last_ai_date === todayArgentinaISO
                      ? user.daily_ai_count
                      : 0;
                  const isBusy = busyUserId === user.id;
                  const isOwnAdmin = user.id === currentAdminUserId;
                  const isCopied = copiedId === user.id;
                  const linkedGoogle = isGoogleAccount(user);

                  return (
                    <TableRow key={user.id}>
                      <TableCell className="min-w-[260px]">
                        <div className="flex flex-col gap-1">
                          <div className="flex flex-wrap items-center gap-1.5">
                            {linkedGoogle ? (
                              <>
                                <Badge
                                  variant="outline"
                                  className="border-success/40 bg-success/10 text-success"
                                >
                                  Google
                                </Badge>
                                <span className="font-medium text-foreground">
                                  {user.email}
                                </span>
                                {user.display_name?.trim() && (
                                  <span className="text-xs text-muted-foreground">
                                    ({user.display_name.trim()})
                                  </span>
                                )}
                              </>
                            ) : (
                              <>
                                <Badge variant="secondary">Anónimo</Badge>
                                {user.display_name?.trim() ? (
                                  <>
                                    <span className="font-medium text-foreground">
                                      {user.display_name.trim()}
                                    </span>
                                    <span className="text-xs text-muted-foreground">
                                      (local)
                                    </span>
                                  </>
                                ) : (
                                  <span className="text-xs text-muted-foreground">
                                    Sin vincular con Google
                                  </span>
                                )}
                              </>
                            )}
                            {isOwnAdmin && (
                              <Badge variant="outline">Tu cuenta</Badge>
                            )}
                          </div>
                          <div className="flex flex-wrap items-center gap-1.5 font-mono text-xs text-muted-foreground">
                            <span>
                              {user.id.slice(0, 8)}...{user.id.slice(-6)}
                            </span>
                            <Button
                              type="button"
                              variant="ghost"
                              size="icon-xs"
                              aria-label={`Copiar UUID de ${user.email ?? "cuenta anónima"}`}
                              title="Copiar UUID completo"
                              onClick={() => handleCopyUuid(user.id)}
                            >
                              {isCopied ? (
                                <CheckIcon className="size-3 text-success" />
                              ) : (
                                <CopyIcon className="size-3" />
                              )}
                            </Button>
                            <span className="font-sans text-[11px] text-muted-foreground/80">
                              · Alta: {formatDateAR(user.created_at)}
                            </span>
                          </div>
                        </div>
                      </TableCell>

                      <TableCell>{user.city}</TableCell>

                      <TableCell className="text-right">
                        <div className="flex flex-col items-end">
                          <span className="font-medium tabular-nums">
                            {formatNumberAR(usedToday)}
                          </span>
                          <span className="text-xs text-muted-foreground">
                            Último uso: {formatDateAR(user.last_ai_date)}
                          </span>
                        </div>
                      </TableCell>

                      <TableCell className="min-w-[190px]">
                        <Select
                          items={USER_PLAN_ITEMS}
                          value={user.plan_tier}
                          disabled={isBusy}
                          onValueChange={(nextValue) => {
                            if (
                              nextValue === "free" ||
                              nextValue === "basic_2usd" ||
                              nextValue === "pro_3usd"
                            ) {
                              handlePlanChange(user, nextValue);
                            }
                          }}
                        >
                          <SelectTrigger
                            size="sm"
                            aria-label={`Plan de ${user.email ?? user.id}`}
                          >
                            <SelectValue />
                          </SelectTrigger>
                          <SelectContent>
                            <SelectGroup>
                              {USER_PLAN_ITEMS.map((item) => (
                                <SelectItem key={item.value} value={item.value}>
                                  {item.label}
                                </SelectItem>
                              ))}
                            </SelectGroup>
                          </SelectContent>
                        </Select>
                      </TableCell>

                      <TableCell className="min-w-[170px]">
                        <div className="flex items-center gap-2.5">
                          <Switch
                            checked={!user.is_banned}
                            disabled={isBusy || isOwnAdmin}
                            aria-label={
                              user.is_banned
                                ? `Habilitar cuenta de ${user.email ?? user.id}`
                                : `Suspender cuenta de ${user.email ?? user.id}`
                            }
                            onCheckedChange={(checked) =>
                              handleToggleEnabled(user, checked)
                            }
                          />
                          {user.is_banned ? (
                            <Badge variant="destructive">Suspendida</Badge>
                          ) : (
                            <span className="text-xs font-medium text-success">
                              Habilitada
                            </span>
                          )}
                        </div>
                      </TableCell>

                      <TableCell className="min-w-[125px] text-right">
                        {!linkedGoogle && !isOwnAdmin ? (
                          <Button
                            type="button"
                            variant="outline"
                            size="sm"
                            disabled={isBusy || isDeletingSingle}
                            onClick={() => setDeletingUser(user)}
                            aria-label={`Eliminar cuenta anónima ${user.id}`}
                            className="rounded-full border-destructive/40 px-3 text-destructive hover:bg-destructive/10 hover:text-destructive"
                          >
                            <Trash2Icon data-icon="inline-start" />
                            Eliminar
                          </Button>
                        ) : (
                          <span className="inline-flex items-center gap-1 text-xs text-muted-foreground">
                            <ShieldCheckIcon
                              className="size-3.5 text-success"
                              aria-hidden="true"
                            />
                            Vinculada
                          </span>
                        )}
                      </TableCell>
                    </TableRow>
                  );
                })}
              </TableBody>
            </Table>
          )}

          {totalPages > 1 && (
            <div className="mt-4 flex flex-wrap items-center justify-between gap-3 border-t border-border pt-4 text-sm">
              <span className="text-muted-foreground">
                Página {formatNumberAR(page)} de {formatNumberAR(totalPages)} (
                {formatNumberAR(totalCount)} cuentas, {PAGE_SIZE} por página)
              </span>
              <div className="flex items-center gap-2">
                <Button
                  type="button"
                  variant="outline"
                  size="sm"
                  disabled={page <= 1 || isLoadingPage}
                  onClick={() =>
                    void loadPage(
                      page - 1,
                      searchQuery,
                      planFilter,
                      cityFilter,
                      accountTypeFilter,
                    )
                  }
                  className="rounded-full"
                >
                  <ChevronLeftIcon data-icon="inline-start" />
                  Anterior
                </Button>
                <Button
                  type="button"
                  variant="outline"
                  size="sm"
                  disabled={page >= totalPages || isLoadingPage}
                  onClick={() =>
                    void loadPage(
                      page + 1,
                      searchQuery,
                      planFilter,
                      cityFilter,
                      accountTypeFilter,
                    )
                  }
                  className="rounded-full"
                >
                  Siguiente
                  <ChevronRightIcon data-icon="inline-end" />
                </Button>
              </div>
            </div>
          )}
        </CardContent>
      </Card>

      {/* Confirmación de eliminación individual de cuenta anónima */}
      <AlertDialog
        open={Boolean(deletingUser)}
        onOpenChange={(open) => {
          if (!open && !isDeletingSingle) setDeletingUser(null);
        }}
      >
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>¿Eliminar esta cuenta anónima?</AlertDialogTitle>
            <AlertDialogDescription>
              Vas a borrar de forma permanente la cuenta anónima{" "}
              <strong className="font-mono text-xs text-foreground">
                {deletingUser?.id.slice(0, 8)}...{deletingUser?.id.slice(-6)}
              </strong>{" "}
              junto con su perfil en{" "}
              <code className="font-mono text-xs">karrito.users_profile</code>,
              sus datos huérfanos y su registro en{" "}
              <code className="font-mono text-xs">auth.users</code>. Esta acción
              no se puede deshacer.
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel autoFocus disabled={isDeletingSingle}>
              Cancelar
            </AlertDialogCancel>
            <AlertDialogAction
              variant="destructive"
              disabled={isDeletingSingle}
              onClick={handleConfirmDeleteSingle}
            >
              {isDeletingSingle ? (
                <>
                  <Spinner data-icon="inline-start" />
                  Eliminando...
                </>
              ) : (
                "Eliminar cuenta anónima"
              )}
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>

      {/* Confirmación de depuración masiva de anónimos inactivos */}
      <AlertDialog
        open={purgeDialogOpen}
        onOpenChange={(open) => {
          if (!open && !isPurging) {
            setPurgeDialogOpen(false);
          }
        }}
      >
        <AlertDialogContent className="sm:max-w-md">
          <AlertDialogHeader>
            <AlertDialogTitle>Depurar cuentas anónimas inactivas</AlertDialogTitle>
            <AlertDialogDescription>
              Eliminá cuentas anónimas huérfanas o abandonadas tanto de{" "}
              <code className="font-mono text-xs">karrito.users_profile</code>{" "}
              como de <code className="font-mono text-xs">auth.users</code>.
              Nunca se borran cuentas vinculadas con Google, planes pagos ni
              listas compartidas con otras personas.
            </AlertDialogDescription>
          </AlertDialogHeader>

          <div className="flex flex-col gap-3">
            <Field>
              <FieldLabel htmlFor="purge-preset-select">
                Criterio de inactividad
              </FieldLabel>
              <Select
                items={PURGE_PRESET_ITEMS.map((item) => ({
                  label: item.label,
                  value: item.value,
                }))}
                value={purgePreset}
                disabled={isPurging}
                onValueChange={(nextValue) => {
                  if (
                    nextValue === "7d_plus_orphans" ||
                    nextValue === "1d_plus_orphans" ||
                    nextValue === "30d_plus_orphans" ||
                    nextValue === "only_empty_orphans"
                  ) {
                    setPurgePreset(nextValue);
                    void loadPurgePreview(nextValue);
                  }
                }}
              >
                <SelectTrigger id="purge-preset-select">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectGroup>
                    {PURGE_PRESET_ITEMS.map((item) => (
                      <SelectItem key={item.value} value={item.value}>
                        {item.label}
                      </SelectItem>
                    ))}
                  </SelectGroup>
                </SelectContent>
              </Select>
            </Field>

            <div className="rounded-2xl border border-border bg-field px-4 py-3 text-sm">
              {isLoadingPurgeCount ? (
                <span className="inline-flex items-center gap-2 text-muted-foreground">
                  <Spinner className="size-4" />
                  Calculando cuentas alcanzadas...
                </span>
              ) : purgePreviewCount === null ? (
                <span className="text-muted-foreground">
                  No pudimos obtener el conteo previo.
                </span>
              ) : purgePreviewCount === 0 ? (
                <span className="font-medium text-muted-foreground">
                  No hay cuentas anónimas inactivas con este criterio.
                </span>
              ) : (
                <span className="font-medium text-foreground">
                  Se van a eliminar{" "}
                  <strong className="font-bold text-destructive tabular-nums">
                    {formatNumberAR(purgePreviewCount)}
                  </strong>{" "}
                  {purgePreviewCount === 1
                    ? "cuenta anónima inactiva."
                    : "cuentas anónimas inactivas."}
                </span>
              )}
            </div>
          </div>

          <AlertDialogFooter>
            <AlertDialogCancel autoFocus disabled={isPurging}>
              Cancelar
            </AlertDialogCancel>
            <AlertDialogAction
              variant="destructive"
              disabled={
                isPurging ||
                isLoadingPurgeCount ||
                purgePreviewCount === null ||
                purgePreviewCount === 0
              }
              onClick={handleConfirmPurgeInactive}
            >
              {isPurging ? (
                <>
                  <Spinner data-icon="inline-start" />
                  Depurando...
                </>
              ) : (
                "Confirmar depuración"
              )}
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </section>
  );
}
