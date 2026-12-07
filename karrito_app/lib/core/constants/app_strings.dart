/// Visible UI strings in Argentine Spanish (es-AR, Catamarca tone).
/// Rules enforced per `.agents/textos-app-es-ar.md`:
/// - Always voseo (vos, tenés, podés, elegí, tocá, escribí).
/// - Sentence-case headings.
/// - No emojis in UI copy, buttons, or system messages.
/// - Errors state what happened, why, and the concrete action to take.
class AppStrings {
  AppStrings._();

  static const String appName = 'Karrito';

  // Onboarding
  static const String onboardingHeadline = 'Armá tu compra por pasillo';
  static const String onboardingSubtitle =
      'Elegí tu localidad para empezar. Después podés cambiarla en Ajustes.';
  static const String cityLabel = 'Localidad';
  static const String onboardingCard1Title =
      'Armá tu lista ordenada por comercio y pasillo';
  static const String onboardingCard1Body =
      'Escribí, pegá de WhatsApp o dictá todo mezclado aunque juntes comida, panadería, limpieza y ferretería. Karrito separa cada producto en su rubro y su pasillo.';
  static const String onboardingCard1Example =
      '2 kg de papa, pan, lavandina y tornillos -> ordenados por comercio';
  static const String onboardingCard2Title =
      'Tachá productos llevando el total, incluso sin señal';
  static const String onboardingCard2Body =
      'Marcá lo que ya pusiste en el changuito, anotá precios para seguir tu total por comercio y usá la lista en el súper aunque se corte internet.';
  static const String onboardingCard2Example =
      'Funciona sin conexión  ·  Total por comercio y del carrito';
  static const String onboardingCard3Title =
      'Convertí recetas en ingredientes de compra';
  static const String onboardingCard3Body =
      'Escribí el nombre de una comida, pegá una receta o subí una foto: Karrito pasa cantidades chicas a paquetes reales del súper y anota cuánto lleva el plato.';
  static const String onboardingCard3Example =
      '100 g de azúcar -> 1 kg en Almacén (100 g para el flan)';
  static const String onboardingCard4Title =
      'Sincronizá tus listas con una cuenta de Google';
  static const String onboardingCard4Body =
      'Vinculá tu cuenta para guardar tus listas, pasillos y frecuentes en la nube, usarlos en otro celular o compartir listas en vivo.';
  static const String onboardingCard4Example =
      'Respaldo en la nube  ·  Otro celular o compras en vivo';
  static const String onboardingNextButton = 'Siguiente';
  static const String onboardingBackButton = 'Anterior';
  static const String onboardingSkipButton = 'Saltar';
  static const String startShoppingButton = 'Empezar a armar mi lista';
  static const String onboardingGoogleButton =
      'Ingresar con mi cuenta de Google';
  static const String saveGuideButton = 'Volver a la app';
  static const String onboardingFooterNote =
      'Podés entrar con un nombre local o sincronizar tus listas con Google.';
  static const String localNameSheetTitle = '¿Cómo te llamás?';
  static const String localNameSheetBody =
      'Elegí un nombre o apodo para identificar tu cuenta en este teléfono. Si querés, después podés vincular tu cuenta de Google.';
  static const String localNameLabel = 'Nombre o apodo';
  static const String localNameHint = 'Ej: Sofi, Lucas o Casa';
  static const String localNameMinLengthError =
      'Escribí un nombre o apodo de al menos 2 caracteres.';
  static const String localNameContinueButton = 'Continuar';
  static const String localNameEditTitle = 'Cambiar nombre o apodo';
  static const String localNameEditTooltip = 'Editar nombre local';
  static const String localNameSavedNotice = 'Guardamos tu nombre.';

  // Main shopping screen
  static const String listSelectorTooltip = 'Elegir lista';
  static const String switchToLightTooltip = 'Cambiar a modo claro';
  static const String switchToDarkTooltip = 'Cambiar a modo oscuro';
  static const String newListTitle = 'Nueva lista';
  static const String newListHint = 'Ej: Asado del domingo';
  static const String renameListTitle = 'Renombrar lista';
  static const String createListButton = 'Crear lista';
  static const String saveListButton = 'Guardar nombre';
  static const String deleteListButton = 'Borrar lista';
  static const String maxListsReached =
      'Ya tenés 3 listas propias activas. Borrá una para crear otra nueva.';
  static String maxListsReachedForLimit(int limit) =>
      'Ya llegaste al tope de $limit listas propias de tu plan. Borrá una o pasate a un plan superior para sumar más.';
  static const String cannotDeleteLastList =
      'Necesitás al menos una lista activa. Creá otra antes de borrar esta.';
  static String deleteListConfirmBody(String title) =>
      'Se va a borrar "$title" junto con todos sus productos guardados.';
  static String leaveSharedListConfirmBody(String title) =>
      'Vas a salir de la lista compartida "$title". Podés volver a entrar después con el código.';

  static const String inputHint = 'Agregar un producto…';
  static const String searchInListHint = 'Buscar en esta lista…';
  static const String clearSearchTooltip = 'Limpiar búsqueda';
  static const String clearSearchButton = 'Limpiar búsqueda';
  static String searchResultsHeader(int count) => count == 1
      ? '1 coincidencia en esta lista'
      : '$count coincidencias en esta lista';
  static String searchNoResultsTitle(String query) =>
      'No encontramos "$query" en esta lista.';
  static const String searchNoResultsBody =
      'Probá con otro nombre o buscá por marca.';
  static const String addItemsButton = 'Agregar';
  static const String pasteClipboardButton = 'Pegar';
  static const String clipboardEmptyNotice =
      'No hay texto copiado en el portapapeles.';
  static const String clipboardPastedNotice =
      'Pegamos tu texto desde el portapapeles.';
  static const String frequentButton = 'Frecuentes';
  static const String reorderAislesButton = 'Ordenar pasillos';
  static const String markAllStoreButton = 'Marcar todo';
  static const String unmarkAllStoreButton = 'Desmarcar todo';
  static const String undoButton = 'Deshacer';
  static String markAllStoreSuccessNotice(int count, String storeName) =>
      count == 1
      ? 'Marcamos 1 producto de $storeName.'
      : 'Marcamos $count productos de $storeName.';
  static String unmarkAllStoreSuccessNotice(int count, String storeName) =>
      count == 1
      ? 'Desmarcamos 1 producto de $storeName.'
      : 'Desmarcamos $count productos de $storeName.';
  static String clearCheckedButton(int count) => 'Limpiar tachados ($count)';
  static const String clearCheckedConfirmTitle = 'Limpiar productos tachados';
  static String clearCheckedConfirmBody(int count, [String? storeName]) {
    if (storeName != null && storeName.trim().isNotEmpty) {
      return count == 1
          ? 'Se va a eliminar 1 producto tachado de "$storeName" en esta lista.'
          : 'Se van a eliminar $count productos tachados de "$storeName" en esta lista.';
    }
    return count == 1
        ? 'Se va a eliminar 1 producto tachado de toda la lista actual.'
        : 'Se van a eliminar los $count productos tachados de toda la lista actual (todos los rubros).';
  }

  static const String clearCheckedConfirmButton = 'Limpiar';
  static String clearCheckedSuccessNotice(int count) => count == 1
      ? 'Eliminamos 1 producto tachado de esta lista.'
      : 'Eliminamos $count productos tachados de toda la lista.';
  static const String pullToRefreshCompletedNotice =
      'Lista y ofertas locales actualizadas.';
  static const String processingItemsLabel = 'Ordenando tu lista...';

  static const String wakelockOnTooltip = 'Pantalla encendida activada';
  static const String wakelockOffTooltip = 'Mantener pantalla encendida';
  static const String shareListTooltip = 'Compartir lista';
  static const String settingsTooltip = 'Abrir ajustes';
  static const String profileMenuTooltip = 'Abrir menú de perfil';

  // Profile menu & Guide/FAQ
  static const String profileMenuTitle = 'Tu perfil';
  static const String profileAvatarPickerLabel = 'Elegí tu avatar';
  static const String profileGooglePhotoLabel = 'Foto de Google';
  static const String profilePreferencesOption = 'Preferencias';
  static const String profilePreferencesSubtitle =
      'Tema, localidad, sonido, vibración y respaldo.';
  static const String profileGuideFaqOption =
      'Guía básica y preguntas frecuentes';
  static const String profileGuideFaqSubtitle =
      'Tutorial paso a paso y respuestas rápidas sobre Karrito.';
  static const String profileSupportOption = 'Soporte';
  static const String profileSupportSubtitle =
      'Reportá un problema, enviá una consulta o sugerencia.';
  static const String profileSignOutOption = 'Cerrar sesión';
  static const String profileSignOutSubtitle =
      'Pasás a modo invitado sin borrar tus listas guardadas.';
  static const String profileSignInGoogleOption = 'Ingresar con Google';
  static const String profileSignInGoogleSubtitle =
      'Respaldá y sincronizá tus listas en la nube.';
  static const String signedOutNotice =
      'Cerraste sesión. Seguís en modo invitado con todas tus listas guardadas en este teléfono.';
  static const String guideFaqTitle = 'Guía básica y preguntas frecuentes';
  static const String guideTutorialSectionTitle = 'Cómo aprovechar Karrito';

  // Aisle reordering
  static const String reorderAislesTitle = 'Ordenar pasillos';
  static String reorderAislesSubtitle(String store) =>
      'Arrastrá los pasillos de $store en el orden en que recorrés tu local.';
  static const String reorderResetButton = 'Orden habitual';
  static const String reorderMovingBadge = 'Moviendo';
  static const String reorderNoItemsBadge = 'Sin ítems';
  static String reorderInListBadge(int count) => '$count en lista';
  static const String reorderTipTitle = 'Recorrido por comercio';
  static const String reorderTipBody =
      'Karrito recuerda este orden por separado para cada comercio sin mezclar tus locales.';
  static const String saveOrderButton = 'Guardar orden';
  static String reorderSuccessNotice(String store) =>
      'Guardamos tu orden de pasillos para $store.';

  // Frequent items sheet
  static const String frequentItemsTitle = 'Productos frecuentes';
  static const String frequentItemsSubtitle =
      'Sumá tus compras habituales en un toque sin gastar consultas.';
  static const String frequentSearchLabel = 'Buscar producto frecuente';
  static const String frequentSearchHint =
      'Escribí para filtrar tu lista habitual';
  static const String frequentEmptyTitle =
      'Todavía no tenés productos frecuentes';
  static const String frequentEmptyBody =
      'Cada producto que cargues se guarda acá para sumarlo después sin gastar consultas.';
  static const String frequentNoMatches =
      'No encontramos productos frecuentes con ese nombre.';
  static const String removeFrequentTooltip = 'Quitar de frecuentes';
  static String addedFromFrequentNotice(String name) =>
      'Sumamos "$name" desde tus frecuentes.';
  static const String frequentAddedBadge = 'Agregado';
  static const String frequentDoneButton = 'Listo, volver a la lista';
  static String frequentSessionCount(int count) =>
      count == 1 ? '1 agregado' : '$count agregados';
  static const String doneButton = 'Listo';

  // Connection & pending AI banner
  static const String offlineBannerTitle = 'Estás sin señal';
  static const String offlineBannerBody =
      'Lo que cargues queda guardado en el teléfono. Cuando vuelva internet se ordena solo.';
  static String pendingAiBanner(int count) => count == 1
      ? 'Tenés 1 producto guardado sin conexión listo para ordenar.'
      : 'Tenés $count productos guardados sin conexión listos para ordenar.';
  static const String reprocessNowButton = 'Ordenar ahora';
  static const String retryingPendingLabel = 'Ordenando pendientes...';

  // Empty state & list sections
  static const String emptyListTitle = 'Tu lista todavía está vacía';
  static const String emptyListBody =
      'Escribí arriba lo que necesitás comprar, por ejemplo "pan, lavandina y foco led", y tocá el botón +.';
  static String pendingCountBadge(int pending, int total) => '$pending/$total';
  static const String allCheckedInStore =
      'Ya tachaste todo lo de este comercio.';
  static const String pendingOfflineBadge = 'Sin señal';
  static const String liveListBadge = 'En vivo';

  // Item actions & edit sheet
  static const String editItemTitle = 'Editar producto';
  static const String itemNameLabel = 'Producto';
  static const String itemNameHint = 'Ej: Papa negra';
  static const String itemBrandLabel = 'Marca (opcional)';
  static const String itemBrandHint = 'Ej: La Serenísima, Marolio';
  static const String itemQuantityLabel = 'Cantidad';
  static const String itemUnitLabel = 'Unidad';
  static const String itemStoreLabel = 'Comercio';
  static const String itemAisleLabel = 'Pasillo';
  static const String selectCityTitle = 'Elegí tu localidad';
  static const String selectUnitTitle = 'Elegí la unidad';
  static const String unitGroupWeight = 'Peso';
  static const String unitGroupVolume = 'Volumen';
  static const String unitGroupPresentation = 'Presentación';
  static const String otherPresentationChip = 'Otra presentación';
  static const String selectStoreTitle = 'Elegí el comercio';
  static const String selectAisleTitle = 'Elegí el pasillo';
  static const String saveShortButton = 'Guardar';
  static const String removeShortButton = 'Quitar';
  static const String saveItemButton = 'Guardar cambios';
  static const String deleteItemButton = 'Quitar de la lista';
  static String deleteItemConfirmBody(String name) =>
      'Se va a quitar "$name" de esta lista.';
  static const String cancelButton = 'Cancelar';
  static const String deleteButton = 'Borrar';

  // Share formatting & collaborative live lists
  static const String shareEmptyListError =
      'Tu lista no tiene productos pendientes para compartir. Agregá algo o destachá un ítem.';
  static const String shareHeader = 'Lista de compras - Karrito';
  static const String shareRemainingCheckedNote =
      'Solo se incluyeron los productos que faltan comprar.';
  static const String shareOptionsTitle = 'Compartir y colaborar';
  static const String shareAsTextOption = 'Enviar lista por WhatsApp';
  static const String shareAsTextSubtitle =
      'Manda los productos pendientes agrupados por comercio y pasillo.';
  static const String shareLiveOption = 'Compartir lista en vivo';
  static const String shareLiveSubtitle =
      'Generá un código de 6 caracteres y un QR para tachar juntos al instante.';
  static const String shareJoinOption = 'Unirme a una lista';
  static const String shareJoinSubtitle =
      'Ingresá un código de 6 caracteres o escaneá el QR de otra persona.';
  static const String joinWithCodeButton = 'Unirme a una lista';
  static const String joinSheetTitle = 'Unirme a una lista';
  static const String joinCodeLabel = 'Código de 6 caracteres';
  static const String joinCodeHint = 'Ej: K7M4P9';
  static const String joinSubmitButton = 'Unirme';
  static const String scanQrButton = 'Escanear código QR';
  static const String qrScannerTitle = 'Escanear código QR';
  static const String qrScannerHint =
      'Apuntá la cámara al código QR de la lista compartida.';
  static const String qrScannerInvalidCode =
      'Ese código QR no corresponde a una lista de Karrito. Probá con otro QR o escribí el código a mano.';
  static const String qrScannerPermissionError =
      'No pudimos abrir la cámara. Habilitá el permiso de cámara en tu teléfono o ingresá el código de 6 caracteres a mano.';
  static const String qrScannerTorchTooltip = 'Encender o apagar linterna';
  static const String liveQrCaption =
      'Escaneá este QR desde Karrito para unirte al instante';
  static const String invalidShareCodeError =
      'Escribí un código válido de 6 letras o números para unirte a la lista.';
  static const String liveOfflineError =
      'No tenés conexión a internet ahora. Probá de nuevo cuando vuelva la señal para usar listas en vivo.';
  static const String liveShareTitle = 'Lista compartida en vivo';
  static const String liveShareSubtitle =
      'Mostrá este QR o pasale el código a quien haga las compras con vos para tachar productos al instante.';
  static const String shareCodeLabel = 'Código para compartir';
  static const String copyCodeButton = 'Copiar código';
  static const String codeCopiedNotice = 'Código copiado para compartir.';
  static const String sendInviteButton = 'Enviar por WhatsApp';
  static const String stopLiveShareButton = 'Dejar de compartir en vivo';
  static const String stopLiveShareConfirmTitle = 'Dejar de compartir en vivo';
  static String stopLiveShareConfirmBody(String title) =>
      'Se va a cerrar el acceso compartido de "$title" y los invitados dejarán de recibir cambios en vivo. Tus productos siguen guardados.';
  static const String stopLiveShareConfirmButton = 'Dejar de compartir';
  static const String stopLiveShareSuccessNotice =
      'Cerraste el modo en vivo. La lista volvió a ser solo tuya.';
  static const String leaveSharedListButton = 'Salir de esta lista';
  static const String leaveSharedListConfirmTitle = 'Salir de la lista';
  static String leaveSharedListSuccessNotice(String title) =>
      'Saliste de la lista compartida "$title".';
  static const String proLiveSheetTitle = 'Listas en vivo en el plan Pro';
  static const String proLiveSheetBody =
      'Crear listas colaborativas en vivo con código compartido forma parte del plan Pro (\$ 3 USD por mes). Igual podés unirte gratis a la lista de otra persona si te pasan un código.';
  static const String proLiveUnderstandButton = 'Entendido';
  static String liveJoinedNotice(String title) =>
      'Te uniste a "$title". Ya podés ver y tachar productos en vivo.';
  static String liveInviteMessage(String title, String code) =>
      'Sumate a mi lista "$title" en vivo en Karrito. Entrá a Tus listas -> Unirme con código e ingresá: $code';
  static const String guestShareSuggestionTitle = 'Respaldá tus listas';
  static const String guestShareSuggestionBody =
      'Estás usando modo invitado. Si vinculás tu cuenta de Google en Ajustes no perdés tus listas ni tu orden de pasillos si cambiás de teléfono.';
  static const String goToSettingsButton = 'Ir a Ajustes';

  // Google account & cloud sync
  static const String cloudBackupSection = 'Cuenta y respaldo';
  static const String guestAccountTitle = 'Modo invitado';
  static const String guestAccountSubtitle =
      'Vinculá tu Google para guardar tus listas, pasillos y frecuentes en la nube y recuperarlos en otro celular.';
  static const String linkedAccountTitle = 'Cuenta vinculada con Google';
  static const String linkGoogleButton = 'Vincular con Google';
  static const String linkingGoogleLabel = 'Vinculando cuenta...';
  static const String syncNowButton = 'Sincronizar ahora';
  static const String syncingNowLabel = 'Sincronizando...';
  static const String googleLinkedNotice =
      'Cuenta vinculada. Ya respaldamos tus listas, pasillos y frecuentes.';
  static const String googleLinkedSyncPendingNotice =
      'Cuenta vinculada con Google. Tocá Sincronizar ahora cuando mejore la señal para subir el respaldo.';
  static const String googleOfflineError =
      'No pudimos vincular tu cuenta porque no hay conexión a internet. Probá cuando vuelva la señal.';
  static const String googleTokenError =
      'No pudimos completar la verificación con Google. Probá de nuevo en unos segundos.';
  static const String googleErrorDialogTitle = 'Error al vincular con Google';
  static const String syncErrorDialogTitle = 'Error al sincronizar cuenta';
  static const String closeDialogButton = 'Cerrar';
  static const String syncCompletedNotice =
      'Sincronización completa con tu cuenta.';
  static const String syncFailedError =
      'No pudimos sincronizar ahora. Tus cambios siguen seguros en el teléfono y se suben cuando mejore la señal.';

  // Errors & feedback
  static const String emptyInputError =
      'Escribí al menos un producto arriba para poder agregarlo a la lista.';
  static const String noProductsDetectedError =
      'No encontramos productos para agregar en ese texto. Probá escribiendo artículos de compra, como "2 kg de papa, leche y pan".';
  static const String invalidItemNameError =
      'El nombre del producto no puede quedar vacío. Escribí cómo querés llamarlo.';
  static const String invalidListNameError =
      'Escribí un nombre corto para identificar la lista.';
  static const String localSavedNotice =
      'Listo, sumado desde tus productos frecuentes.';
  static String addedItemsNotice(int total, {int? fromLocal}) {
    if (fromLocal != null && fromLocal == total) {
      return total == 1
          ? 'Producto agregado al instante desde tu historial.'
          : 'Agregamos $total productos al instante desde tu historial.';
    }
    return total == 1
        ? 'Agregamos 1 producto a tu lista.'
        : 'Agregamos $total productos a tu lista.';
  }

  static const String savedOfflineNotice =
      'No hay señal ahora. Lo guardamos en el teléfono bajo "Sin clasificar (sin señal)" para ordenarlo cuando vuelva internet.';
  static const String reprocessSuccessNotice =
      'Listo, ordenamos los productos que estaban esperando señal.';
  static const String wakelockEnabledNotice =
      'Pantalla encendida activada para la compra.';
  static const String wakelockDisabledNotice =
      'Pantalla encendida desactivada.';

  static const String dailyLimitError =
      'Alcanzaste los 3 armados automáticos de hoy en el Plan Gratis. Los productos frecuentes siguen sin límite, podés volver mañana o elegir un plan superior.';
  static const String aiLimitDialogTitle = 'Llegaste al límite diario';
  static String aiLimitDialogBody({
    required int limit,
    required String planName,
    required bool canUpgrade,
  }) {
    if (canUpgrade) {
      return 'Usaste tus $limit armados automáticos de hoy en el $planName. Podés seguir sumando productos frecuentes o editando a mano sin límite, volver mañana o pasarte a un plan con más consultas disponibles.';
    }
    return 'Usaste tus $limit armados automáticos de hoy en el $planName. Podés seguir sumando productos frecuentes o editando a mano sin límite y a las 00:00 se renueva tu cupo.';
  }

  static const String aiCharLimitDialogTitle =
      'Texto demasiado largo para tu plan';
  static String aiCharLimitDialogBody({
    required int maxChars,
    required int actualChars,
    required String planName,
    required bool canUpgrade,
  }) {
    if (canUpgrade) {
      return 'Tu envío tiene $actualChars caracteres y el $planName permite hasta $maxChars caracteres por envío. Dividilo en partes más cortas o pasate a un plan superior.';
    }
    return 'Tu envío tiene $actualChars caracteres y el tope por envío es de $maxChars caracteres. Dividilo en partes más cortas e intentá de nuevo.';
  }

  static String aiUsageAvailableLabel(int remaining, int limit) =>
      '${remaining < 0 ? 0 : remaining}/$limit disponibles';
  static const String viewPlansButton = 'Ver planes';

  // Basic guide counters explanation
  static const String guideCountersSectionTitle = 'Contadores de carga';
  static const String guideAvailableCounterTitle =
      'Qué indica "X/Y disponibles"';
  static const String guideAvailableCounterBody =
      'Muestra cuántos armados automáticos de lista te quedan hoy según tu plan: 3 por día en Plan Gratis, 15 en Plan Básico y 50 en Plan Pro. Se renuevan todos los días a las 00:00 y nunca se descuentan cuando agregás productos desde Frecuentes ni al editar o tildar ítems.';
  static const String guideCharCounterTitle =
      'Qué indica el contador de caracteres';
  static const String guideCharCounterBody =
      'Muestra el largo del texto que escribiste frente al tope permitido por envío de texto o receta según tu plan: hasta 500 caracteres en Gratis, 1.500 en Básico y 3.000 en Pro.';

  // Support screen & friendly error dialog
  static const String supportScreenTitle = 'Soporte';
  static const String supportIntro =
      'Contanos qué pasó o qué necesitás. Adjuntamos automáticamente la versión de Karrito y los datos básicos de tu equipo para ayudarte más rápido.';
  static const String supportReasonLabel = 'Motivo';
  static const String supportReasonSheetTitle = 'Elegí el motivo';
  static const List<String> supportReasons = <String>[
    'Error en la aplicación',
    'Problema con mi cuenta',
    'Consulta sobre suscripción',
    'Sugerencia',
  ];
  static const String supportErrorCodeLabel = 'Código de error (opcional)';
  static const String supportErrorCodeHint = 'Ej: KRT-AUTH-01';
  static const String supportDescriptionLabel = 'Contanos qué estabas haciendo';
  static const String supportDescriptionHint =
      'Describí brevemente el problema o tu consulta...';
  static const String supportDescriptionRequiredError =
      'Escribí una breve descripción para que podamos ayudarte.';
  static const String supportSubmitButton = 'Enviar reporte';
  static const String supportSendingLabel = 'Enviando reporte...';
  static const String supportSentSuccessNotice =
      'Recibimos tu reporte. Gracias por avisarnos.';
  static const String supportFallbackNotice =
      'No pudimos enviar el reporte al servidor en este momento. Podés mandarnos los mismos datos por correo tocando el botón de abajo.';
  static const String supportSendEmailButton = 'Enviar por correo';
  static const String supportEmailLaunchError =
      'No encontramos una app de correo disponible. Podés escribirnos directo a jooako7@gmail.com.';
  static const String contactSupportButton = 'Contactar soporte';
  static const String supportEmailAddress = 'jooako7@gmail.com';
  static const String settingsSupportTitle = 'Soporte y reportes';
  static const String settingsSupportSubtitle =
      'Avisanos ante un error o enviá consultas sobre tu cuenta o plan.';
  static const String settingsSupportButton = 'Abrir soporte';
  static const String networkFallbackError =
      'No pudimos conectarnos con el servidor en este momento. Guardamos tus productos en el teléfono para no perderlos.';
  static const String genericProcessingError =
      'No pudimos ordenar esa carga ahora. Probá separarla por comas o revisá tu conexión e intentá de nuevo.';

  // Settings screen
  static const String settingsTitle = 'Ajustes';
  static const String settingsAppearanceSection = 'Apariencia y pantalla';
  static const String settingsLocationSection = 'Localidad';
  static const String settingsShoppingSection = 'Preferencias de compra';
  static const String settingsGeneralSection = 'Preferencias';
  static const String settingsAppearanceLabel = 'Tema de la app';
  static const String themeSystemLabel = 'Sistema';
  static const String themeLightLabel = 'Claro';
  static const String themeDarkLabel = 'Oscuro';
  static const String settingsKeepScreenOnTitle = 'Mantener pantalla encendida';
  static const String settingsKeepScreenOnSubtitle =
      'Evita que el teléfono se bloquee mientras recorrés las góndolas.';
  static const String settingsEnterKeySubmitsTitle =
      'Tecla Enter agrega el producto';
  static const String settingsEnterKeySubmitsSubtitle =
      'Al desactivarlo, la tecla Enter inserta un salto de línea para escribir varios productos juntos.';
  static const String settingsSoundOnCheckTitle = 'Sonido al tachar';
  static const String settingsSoundOnCheckSubtitle =
      'Reproduce un pulso corto y limpio cuando tachás un producto.';
  static const String settingsVibrationOnCheckTitle = 'Vibración al tachar';
  static const String settingsVibrationOnCheckSubtitle =
      'Acompaña cada producto tachado con una vibración breve.';
  static const String settingsRemindersTitle =
      'Recordatorios de compras pendientes';
  static const String settingsRemindersSubtitle =
      'Te avisa a las 4 horas si te quedaron productos sin tachar en la lista.';
  static const String settingsTestReminderTitle =
      'Probar recordatorio de compra';
  static const String settingsTestReminderSubtitle =
      'Enviá una notificación de prueba ahora para verificar que los avisos llegan a tu teléfono.';
  static const String settingsTestReminderButton = 'Probar';
  static const String testReminderSentNotice =
      'Enviamos una notificación de prueba. Revisá la barra de notificaciones.';
  static const String testReminderExampleTitle =
      'Recordatorio de compra (prueba)';
  static const String testReminderExampleBody =
      'Ejemplo: te quedan 3 productos sin tachar en "Compra semanal" (1/2 kg Tomate, Leche, Pan).';
  static const String remindersEnabledNotice =
      'Recordatorios de compras pendientes activados.';
  static const String remindersDisabledNotice =
      'Recordatorios de compras pendientes desactivados.';
  static const String remindersPermissionDeniedError =
      'No pudimos activar los recordatorios porque las notificaciones están desactivadas. Habilitalas desde los ajustes del teléfono.';
  static const String reminderNotificationTitle =
      'Te quedaron productos pendientes';
  static String reminderNotificationBody(int pendingCount, String listTitle) =>
      pendingCount == 1
      ? 'Tenés 1 producto sin tachar en "$listTitle".'
      : 'Tenés $pendingCount productos sin tachar en "$listTitle".';
  static String reminderNotificationBodyWithItems(
    int pendingCount,
    String listTitle,
    List<String> sampleItems,
  ) {
    final cleaned = sampleItems
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(3)
        .toList();
    if (cleaned.isEmpty) {
      return reminderNotificationBody(pendingCount, listTitle);
    }
    final prefix = pendingCount == 1
        ? 'Te queda 1 producto en "$listTitle"'
        : 'Te quedan $pendingCount productos en "$listTitle"';
    final suffix = pendingCount > cleaned.length ? ' y más.' : '.';
    return '$prefix: ${cleaned.join(', ')}$suffix';
  }

  static String switchQuantityFormatChip(String targetLabel, String unit) =>
      'Pasar a $targetLabel $unit';
  static const String settingsActiveBadge = 'Activo';
  static const String settingsLocalBadge = 'Local';
  static const String settingsNoBackupBadge = 'Sin respaldo';
  static const String settingsBackedUpBadge = 'Respaldada';
  static const String settingsCityHelper =
      'Usamos tu localidad para adaptar la experiencia a los comercios de tu zona.';
  static const String settingsGuideTitle = 'Guía básica y preguntas frecuentes';
  static const String settingsGuideSubtitle =
      'Tutorial paso a paso y respuestas rápidas sobre Karrito.';
  static const String settingsViewGuideButton = 'Abrir guía';
  static const String settingsFooterNote =
      'Karrito · Pensado para hacer las compras sin vueltas.';
  static const String editItemSubtitle = 'Corregí cantidad, comercio o pasillo';
  static const String editItemLearnTip =
      'Si cambiás el comercio o el pasillo, Karrito lo recuerda para tu próxima compra.';

  // FAQ (9 preguntas extendidas en español argentino para testers y usuarios)
  static const String faqSectionTitle = 'Preguntas frecuentes';
  static const List<({String question, String answer})>
  faqEntries = <({String question, String answer})>[
    (
      question: '¿Qué es Karrito y para qué sirve?',
      answer:
          'Karrito arma tu lista de compras ordenada por comercio y por pasillo. Escribís o pegás todo de corrido, aunque mezcles comida, remedios y tornillos, y la app separa cada producto según el local donde se compra.',
    ),
    (
      question: '¿Cómo me ayuda en las recetas?',
      answer:
          'Tocás el botón Recetas, escribís un plato (por ejemplo "Flan casero para 6 personas") o subís una foto de la receta. Karrito convierte cantidades chicas como 100 g de azúcar o 150 ml de aceite en paquetes enteros del súper (1 kg o 1 litro) y anota cuánto lleva la receta para no comprar de más.',
    ),
    (
      question: '¿Cómo comparto la lista en vivo?',
      answer:
          'Con el plan Pro tocás Compartir y elegís "Compartir lista en vivo" para generar un código de 6 caracteres y un código QR. La otra persona escanea el QR o carga el código desde "Unirme a una lista" y ambos tachan productos al instante.',
    ),
    (
      question: '¿Puedo usar la app sin conexión?',
      answer:
          'Sí. Todas tus listas y productos se guardan primero en el teléfono. Podés tachar, editar y agregar productos conocidos en el súper aunque se corte internet; cuando vuelve la señal, Karrito ordena los pendientes y sincroniza solo.',
    ),
    (
      question: '¿Cómo se acomodan los pasillos?',
      answer:
          'Tocá "Ordenar pasillos" arriba de las góndolas. Mantené presionado cada pasillo y arrastralo en el orden en que recorrés tu local habitual; Karrito recuerda ese recorrido por separado para cada comercio.',
    ),
    (
      question: '¿Por qué me pide elegir mi localidad?',
      answer:
          'Elegís tu localidad a mano (por ejemplo Andalgalá, Belén, Saujil o Santa María) para ver ofertas y anuncios de comercios de tu zona. Karrito nunca te pide permiso de GPS ni rastrea tu ubicación.',
    ),
    (
      question: '¿Cómo borro o edito un ítem?',
      answer:
          'Mantené presionado cualquier producto o tocá el ícono del lápiz a la derecha. Ahí podés cambiar el nombre, la cantidad, el comercio o el pasillo, o quitarlo de la lista. Cuando corregís un pasillo, Karrito recuerda tu elección para la próxima compra.',
    ),
    (
      question: '¿Cómo elimino los productos tachados?',
      answer:
          'Cuando tenés uno o más productos tachados aparece arriba el botón "Limpiar tachados". Al tocarlo y confirmar, borra los productos ya comprados para liberar espacio rápido y deja solo lo que falta.',
    ),
    (
      question: '¿Tiene costo usar la aplicación?',
      answer:
          'Karrito tiene un Plan Gratis con avisos publicitarios y hasta 3 listas activas. El Plan Básico (\$ 2 USD por mes) quita toda la publicidad y amplía las listas activas y los armados diarios; el Plan Pro (\$ 3 USD por mes) suma más capacidad diaria, dictado por voz, escaneo de fotos y recetas, calculadora de changuito y listas en vivo.',
    ),
  ];

  // Phase 5: Local ads cascade & interstitial
  static const String sponsoredLocalBadge = 'Comercio local auspiciado';
  static const String houseAdBadge = 'Recomendado';
  static const String regionalOfferBadge = 'Oferta regional';
  static String adSkipIn(int seconds) => 'Saltar en ${seconds}s';
  static const String adCloseButton = 'Cerrar';
  static const String adOpenOfferCta = 'Ver oferta del comercio';
  static const String adOpenDetailsCta = 'Ver más';
  static const String adWhatsAppCta = 'Pedir por WhatsApp al comercio';
  static const String adMapsCta = 'Cómo llegar con Google Maps';

  // Core platform lifecycle blocking gates
  static const String coreMaintenanceTitle = 'Estamos en mantenimiento';
  static const String coreMaintenanceDefaultBody =
      'Estamos mejorando Karrito para que funcione más rápido. Volvé a probar en unos minutos.';
  static const String coreDisabledTitle = 'Aplicación no disponible';
  static const String coreDisabledDefaultBody =
      'Karrito está pausada temporalmente. Probá de nuevo más tarde.';
  static const String coreUpdateRequiredTitle = 'Actualizá Karrito para seguir';
  static String coreUpdateRequiredBody({String? minVersion}) {
    final trimmed = minVersion?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return 'Necesitás actualizar a la versión $trimmed o superior desde Google Play para seguir usando tus listas.';
    }
    return 'Hay una versión nueva obligatoria disponible en Google Play. Actualizá la aplicación para continuar.';
  }

  static const String coreUpdateButton = 'Actualizar en Google Play';
  static const String appUpdateAvailableTitle =
      'Hay una versión nueva de Karrito disponible';
  static const String appUpdateAvailableBody =
      'Actualizá desde Google Play para sumar las últimas mejoras y correcciones sin perder tus listas.';
  static const String appUpdateLaterButton = 'Más tarde';
  static const String coreAccountBlockedTitle = 'Tu cuenta está suspendida';
  static const String coreAccountBlockedBody =
      'El acceso a Karrito se encuentra suspendido para esta cuenta. Podés cerrar sesión o escribirnos desde Soporte si creés que es un error.';
  static const String coreRetryButton = 'Reintentar';
  static const String coreSignOutButton = 'Cerrar sesión';
  static const String adUpsellTitle = '¿Querés comprar sin anuncios?';
  static const String adUpsellSubtitle =
      'Pasate a Karrito Básico o Pro desde \$ 2 USD/mes.';
  static const String adViewPlansButton = 'Ver planes';

  // Phase 5: Subscriptions & PlansScreen (monthly only, no annual option)
  static const String plansTitle = 'Planes y suscripciones';
  static const String plansSubtitle =
      'Elegí el plan mensual que mejor se adapte a tus compras.';
  static const String profilePlansOption = 'Planes y suscripciones';
  static const String profilePlansSubtitle =
      'Quitá anuncios y desbloqueá voz, fotos, recetas y calculadora.';
  static const String planFreeName = 'Plan Gratis';
  static const String planBasicName = 'Plan Básico';
  static const String planProName = 'Plan Pro';
  static const String planMostChosenBadge = 'Más elegido';
  static const String planCurrentBadge = 'Tu plan actual';
  static const String planActiveOnDevice = 'Activo en este dispositivo';
  static const String chooseBasicButton = 'Elegir Plan Básico';
  static const String chooseProButton = 'Elegir Plan Pro';
  static const String restorePurchasesButton = 'Restaurar compras';
  static const String plansUpgradeButton = 'Subir de plan';
  static const String plansTrustNote =
      'Cobro mensual administrado desde Google Play Store. Sin plan anual ni cargos ocultos; podés cancelar cuando quieras.';

  // Phase 5: Pro features (Voice, Photo/Screenshot, Recipes/Projects, Cart Calculator)
  static const String voiceInputTooltip = 'Dictar lista por voz';
  static const String voiceRecordingTitle = 'Escuchando tu dictado...';
  static const String voiceStopAndSendButton = 'Enviar dictado';
  static const String voiceLimitHint = 'Máximo 60 segundos · audio M4A liviano';
  static const String scanPhotoTooltip = 'Escanear foto o captura';
  static const String scanSourceTitle = 'Escanear lista con foto';
  static const String scanCameraOption = 'Sacar foto a lista en papel';
  static const String scanCameraSubtitle =
      'Ideal para notas escritas a mano o listas en la heladera.';
  static const String scanGalleryOption =
      'Elegir captura de WhatsApp o galería';
  static const String scanGallerySubtitle =
      'Seleccioná una captura de pantalla o foto guardada.';
  static const String cameraPermissionTitle = 'Permiso de cámara desactivado';
  static const String cameraPermissionBody =
      'Para sacar fotos de tus listas o recetas, habilitá el permiso de cámara desde los ajustes de la aplicación.';
  static const String galleryPermissionTitle = 'Permiso de galería desactivado';
  static const String galleryPermissionBody =
      'Para elegir capturas o fotos guardadas, habilitá el permiso de fotos desde los ajustes de la aplicación.';
  static const String microphonePermissionTitle =
      'Permiso de micrófono desactivado';
  static const String microphonePermissionBody =
      'Para dictar productos por voz, habilitá el permiso de micrófono desde los ajustes de la aplicación.';
  static const String openAppSettingsButton = 'Abrir ajustes';
  static const String notNowButton = 'Ahora no';
  static const String proMediaOfflineError =
      'Necesitás conexión a internet para procesar audios, fotos o recetas automáticamente. Probá de nuevo cuando vuelva la señal.';
  static const String importRecipeButton = 'Recetas';
  static const String importRecipeBannerSubtitle =
      'Pasá de una comida o foto a paquetes reales del súper';
  static const String importRecipeTitle = 'Armar compras desde una receta';
  static const String importRecipeSubtitle =
      'Escribí una comida o subí la foto de una receta. Karrito convierte 100 g o 150 ml en paquetes reales y anota cuánto pide la receta.';
  static const String importRecipeLabel = 'Nombre de la comida o ingredientes';
  static const String importRecipeHint =
      'Ej: Flan casero para 6 personas, o pegá los ingredientes acá...';
  static const String importRecipeSubmitButton = 'Generar ingredientes';
  static const String importRecipeCameraButton = 'Sacar foto';
  static const String importRecipeGalleryButton = 'Galería o captura';
  static const String importRecipeAnalyzingLabel =
      'Normalizando ingredientes a paquetes reales...';
  static const String importRecipePreviewHeading =
      'Elegí qué ingredientes sumar';
  static const String importRecipeSelectAll = 'Marcar todos';
  static const String importRecipeClearAll = 'Desmarcar';
  static String importRecipeAddSelected(int count) =>
      count == 1 ? 'Agregar 1 ingrediente' : 'Agregar $count ingredientes';
  static const String importRecipeBackToEdit = 'Cambiar receta';
  static const String recipeNoItemsDetectedError =
      'No pudimos sacar ingredientes de ese texto. Probá pegando una receta con alimentos y cantidades.';
  static const String recipePhotoNoItemsDetectedError =
      'No pudimos sacar ingredientes de esa imagen. Probá con una foto más nítida o escribiendo los ingredientes.';
  static const String recipeEmptyError =
      'Escribí el nombre de una comida o subí una foto de la receta para extraer los ingredientes.';

  // Phase 5: Cart price calculator & monthly expenses
  static const String cartPriceLabel = 'Precio en ARS (opcional)';
  static const String cartPriceHint = 'Ej: 3.800';
  static const String cartPutPriceButton = 'Precio';
  static const String cartPriceDialogTitle = 'Anotar precio';
  static const String cartTotalModeLabel = 'Precio total del ítem';
  static const String cartUnitModeLabel = 'Por unidad (multiplica cantidad)';
  static const String cartClearPriceButton = 'Quitar precio';
  static const String cartStoreSubtotalLabel = 'Comercio actual';
  static const String cartTotalLabel = 'Total carrito';
  static const String cartCloseAndSaveButton = 'Cerrar compra y guardar gasto';
  static const String cartMonthlyHistoryButton = 'Gastos del mes';
  static const String cartMonthlyHistoryTitle = 'Gastos del mes';
  static const String cartMonthlyBudgetLabel = 'Presupuesto mensual (ARS)';
  static const String cartAdjustBudgetButton = 'Ajustar tope';
  static const String cartNoPricesToSaveError =
      'Anotá el precio en al menos un producto para guardar el gasto de esta compra.';
  static String cartExpenseSavedNotice(String totalLabel) =>
      'Compra cerrada. Guardamos $totalLabel en tus gastos del mes.';
  static const String cartHistoryEmptyTitle =
      'Todavía no guardaste compras este mes';
  static const String cartHistoryEmptyBody =
      'Anotá los precios mientras comprás y tocá "Cerrar compra y guardar gasto" para llevar el control mensual.';

  // Phase 5: Account & privacy deletion (Google Play requirement)
  static const String accountPrivacySection = 'Cuenta y privacidad';
  static const String deleteAccountButton = 'Eliminar mi cuenta y mis datos';
  static const String deleteAccountSubtitle =
      'Borra permanentemente tu perfil en la nube, tus listas, pasillos, frecuentes e historial en este teléfono.';
  static const String deleteAccountDialogTitle = 'Eliminar cuenta y datos';
  static const String deleteAccountDialogBody =
      'Se van a borrar de forma permanente tu cuenta, tus listas, tus pasillos personalizados, tus productos frecuentes y tu historial de gastos, tanto en la nube como en este teléfono. Esta acción no se puede deshacer.';
  static const String deleteAccountConfirmButton = 'Sí, eliminar todo';
  static const String deletingAccountLabel = 'Eliminando cuenta...';
  static const String accountDeletedNotice =
      'Eliminamos tu cuenta y tus datos. Seguís en modo invitado con una lista nueva.';
}
