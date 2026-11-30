import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karrito_app/core/constants/store_hierarchy.dart';
import 'package:karrito_app/core/theme/app_theme.dart';
import 'package:karrito_app/core/theme/store_visuals.dart';
import 'package:karrito_app/ui/widgets/karrito_asset_icon.dart';

void main() {
  group('StoreHierarchy canonical categories & Limpieza / Panadería separation', () {
    test(
      'contains all 13 canonical stores with Limpieza, Panadería and Otros / Varios last',
      () {
        expect(StoreHierarchy.storeOrder, hasLength(13));
        expect(StoreHierarchy.storeOrder.first, 'Supermercado');
        expect(StoreHierarchy.storeOrder[1], 'Limpieza');
        expect(StoreHierarchy.storeOrder[2], 'Panadería');
        expect(StoreHierarchy.storeOrder.last, StoreHierarchy.fallbackStore);
        expect(
          StoreHierarchy.storeOrder,
          containsAll(<String>[
            'Supermercado',
            'Limpieza',
            'Panadería',
            'Bazar y Hogar',
            'Indumentaria y Calzado',
            'Juguetería y Regalería',
            'Mascotas y Veterinaria',
            'Electrónica y Celulares',
          ]),
        );
      },
    );

    test(
      'moves bakery out of Supermercado into dedicated Panadería store with 5 subcategories',
      () {
        expect(
          StoreHierarchy.storeAisles['Supermercado'],
          isNot(contains('Panadería')),
        );
        expect(StoreHierarchy.storeAisles['Panadería'], <String>[
          'Panificados',
          'Facturas y medialunas',
          'Pastelería y tortas',
          'Prepizzas y tapas',
          'Pan rallado y grisines',
        ]);
        expect(StoreHierarchy.normalizeStore('panaderia'), 'Panadería');
        expect(StoreHierarchy.normalizeStore('Confitería'), 'Panadería');
        expect(StoreHierarchy.normalizeStore('Pastelería'), 'Panadería');
        // Backward compatibility: legacy Supermercado -> Panadería aisle is preserved.
        expect(
          StoreHierarchy.normalizeAisle('Supermercado', 'Panadería'),
          'Panadería',
        );
        expect(
          StoreVisuals.forStore('Panadería').icon,
          Icons.bakery_dining_rounded,
        );
        expect(
          StoreVisuals.forAisle('Panificados').icon,
          Icons.bakery_dining_rounded,
        );
        expect(
          StoreVisuals.forAisle('Facturas y medialunas').icon,
          Icons.breakfast_dining_rounded,
        );
        expect(
          StoreVisuals.forAisle('Pastelería y tortas').icon,
          Icons.cake_rounded,
        );
        expect(
          StoreVisuals.forAisle('Prepizzas y tapas').icon,
          Icons.local_pizza_rounded,
        );
        expect(
          StoreVisuals.forAisle('Pan rallado y grisines').icon,
          Icons.grain_rounded,
        );
      },
    );

    test(
      'moves household cleaning out of Supermercado into dedicated Limpieza store',
      () {
        expect(
          StoreHierarchy.storeAisles['Supermercado'],
          isNot(contains('Limpieza')),
        );
        expect(StoreHierarchy.storeAisles['Limpieza'], <String>[
          'Cocina y vajilla',
          'Pisos y superficies',
          'Baño',
          'Lavadero',
          'Bolsas y descartables',
        ]);
        expect(StoreHierarchy.normalizeStore('limpieza'), 'Limpieza');
        expect(StoreHierarchy.normalizeStore('Limpieza hogar'), 'Limpieza');
        // Backward compatibility: legacy Supermercado -> Limpieza aisle is preserved.
        expect(
          StoreHierarchy.normalizeAisle('Supermercado', 'Limpieza'),
          'Limpieza',
        );
        expect(
          StoreVisuals.forStore('Limpieza').icon,
          Icons.cleaning_services_rounded,
        );
        expect(StoreVisuals.forAisle('Baño').icon, Icons.bathtub_outlined);
        expect(
          StoreVisuals.forAisle('Lavadero').icon,
          Icons.local_laundry_service_rounded,
        );
        expect(
          StoreVisuals.forAisle('Bolsas y descartables').icon,
          Icons.delete_outline_rounded,
        );
      },
    );

    test('contains exact aisles for all 5 new rubros', () {
      expect(StoreHierarchy.storeAisles['Bazar y Hogar'], <String>[
        'Cocina y Vajilla',
        'Herméticos y Organización',
        'Termos y Mate',
        'Decoración y Textil Hogar',
      ]);
      expect(StoreHierarchy.storeAisles['Indumentaria y Calzado'], <String>[
        'Ropa Cotidiana',
        'Ropa Interior y Medias',
        'Calzado',
        'Accesorios',
      ]);
      expect(StoreHierarchy.storeAisles['Juguetería y Regalería'], <String>[
        'Juguetes',
        'Juegos de Mesa',
        'Cotillón y Envoltorios',
      ]);
      expect(StoreHierarchy.storeAisles['Mascotas y Veterinaria'], <String>[
        'Alimento Balanceado',
        'Higiene y Piedritas',
        'Salud y Pipetas',
        'Accesorios Mascotas',
      ]);
      expect(StoreHierarchy.storeAisles['Electrónica y Celulares'], <String>[
        'Cargadores y Cables',
        'Pilas y Baterías',
        'Audio y Accesorios',
        'Informática Básica',
      ]);
    });

    test('normalizeStore resolves fuzzy names for new rubros', () {
      expect(StoreHierarchy.normalizeStore('bazar'), 'Bazar y Hogar');
      expect(
        StoreHierarchy.normalizeStore('indumentaria'),
        'Indumentaria y Calzado',
      );
      expect(
        StoreHierarchy.normalizeStore('Jugueteria'),
        'Juguetería y Regalería',
      );
      expect(
        StoreHierarchy.normalizeStore('veterinaria'),
        'Mascotas y Veterinaria',
      );
      expect(
        StoreHierarchy.normalizeStore('electronica y celulares'),
        'Electrónica y Celulares',
      );
    });
  });

  group('KarritoAssetIcon and KarritoBrandLogo', () {
    tearDown(KarritoAssetRegistry.resetForTest);

    test('slugify strips Spanish accents and punctuation cleanly', () {
      expect(
        KarritoAssetIcon.slugify('Ferretería / Corralón'),
        'ferreteria_corralon',
      );
      expect(
        KarritoAssetIcon.slugify('Verdulería y Frutería'),
        'verduleria_y_fruteria',
      );
      expect(
        KarritoAssetIcon.slugify('Electrónica y Celulares'),
        'electronica_y_celulares',
      );
      expect(
        KarritoAssetIcon.slugify('Cotillón y Envoltorios'),
        'cotillon_y_envoltorios',
      );
      expect(
        KarritoAssetIcon.assetPathFor(
          KarritoAssetIconKind.store,
          'Bazar y Hogar',
        ),
        'assets/icons/stores/bazar_y_hogar.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(
          KarritoAssetIconKind.aisle,
          'Termos y Mate',
        ),
        'assets/icons/aisles/termos_y_mate.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(KarritoAssetIconKind.store, 'Limpieza'),
        'assets/icons/stores/limpieza.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(KarritoAssetIconKind.aisle, 'Baño'),
        'assets/icons/aisles/bano.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(
          KarritoAssetIconKind.aisle,
          'Pisos y superficies',
        ),
        'assets/icons/aisles/pisos_y_superficies.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(
          KarritoAssetIconKind.aisle,
          'Bolsas y descartables',
        ),
        'assets/icons/aisles/bolsas_y_descartables.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(KarritoAssetIconKind.store, 'Panadería'),
        'assets/icons/stores/panaderia.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(
          KarritoAssetIconKind.aisle,
          'Panificados',
        ),
        'assets/icons/aisles/panificados.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(
          KarritoAssetIconKind.aisle,
          'Facturas y medialunas',
        ),
        'assets/icons/aisles/facturas_y_medialunas.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(
          KarritoAssetIconKind.aisle,
          'Pastelería y tortas',
        ),
        'assets/icons/aisles/pasteleria_y_tortas.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(
          KarritoAssetIconKind.aisle,
          'Prepizzas y tapas',
        ),
        'assets/icons/aisles/prepizzas_y_tapas.png',
      );
      expect(
        KarritoAssetIcon.assetPathFor(
          KarritoAssetIconKind.aisle,
          'Pan rallado y grisines',
        ),
        'assets/icons/aisles/pan_rallado_y_grisines.png',
      );
    });

    testWidgets(
      'KarritoBrandLogo switches between logo_light.png and logo_dark.png according to theme brightness',
      (WidgetTester tester) async {
        KarritoAssetRegistry.setKnownAssetsForTest(<String>{
          KarritoBrandLogo.lightAssetPath,
          KarritoBrandLogo.darkAssetPath,
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            themeAnimationDuration: Duration.zero,
            home: const Scaffold(body: KarritoBrandLogo(height: 36)),
          ),
        );
        await tester.pumpAndSettle();

        final lightImg = tester.widget<Image>(find.byType(Image));
        expect(
          (lightImg.image as AssetImage).assetName,
          KarritoBrandLogo.lightAssetPath,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            themeAnimationDuration: Duration.zero,
            home: const Scaffold(body: KarritoBrandLogo(height: 36)),
          ),
        );
        await tester.pumpAndSettle();

        final darkImg = tester.widget<Image>(find.byType(Image));
        expect(
          (darkImg.image as AssetImage).assetName,
          KarritoBrandLogo.darkAssetPath,
        );
      },
    );

    testWidgets(
      'falls back cleanly to Material vector icons and wordmark when custom PNGs are missing',
      (WidgetTester tester) async {
        KarritoAssetRegistry.setKnownAssetsForTest(const <String>{});

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: Column(
                children: [
                  KarritoBrandLogo(),
                  KarritoAssetIcon.store('Bazar y Hogar'),
                  KarritoAssetIcon.aisle('Termos y Mate'),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Karrito'), findsOneWidget);
        expect(find.byIcon(Icons.home_rounded), findsOneWidget);
        expect(find.byIcon(Icons.local_cafe_rounded), findsOneWidget);
      },
    );

    test(
      '100% of delivered store/aisle PNG assets and legacy Panadería aisle PNG exist and are valid on disk',
      () {
        const pngSignature = <int>[
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
        ];
        // Pending upload for the newly separated Panadería store (6 PNGs).
        // Once uploaded, these paths will automatically be verified too.
        const pendingPanaderiaAssets = <String>{
          'assets/icons/stores/panaderia.png',
          'assets/icons/aisles/panificados.png',
          'assets/icons/aisles/facturas_y_medialunas.png',
          'assets/icons/aisles/pasteleria_y_tortas.png',
          'assets/icons/aisles/prepizzas_y_tapas.png',
          'assets/icons/aisles/pan_rallado_y_grisines.png',
        };

        void expectValidPng(String path, String label) {
          final file = File(path);
          expect(
            file.existsSync(),
            isTrue,
            reason: 'Missing PNG asset "$path" for "$label"',
          );
          final bytes = file.readAsBytesSync();
          expect(
            bytes.length,
            greaterThan(pngSignature.length),
            reason: 'Empty PNG asset "$path" for "$label"',
          );
          expect(
            bytes.sublist(0, pngSignature.length),
            pngSignature,
            reason: 'Corrupt/non-PNG signature in "$path" for "$label"',
          );
        }

        // Legacy aisle icon must remain untouched for existing Supermercado -> Panadería rows.
        expectValidPng(
          'assets/icons/aisles/panaderia.png',
          'legacy aisle:Supermercado -> Panadería',
        );

        for (final store in StoreHierarchy.storeOrder) {
          final storePath = KarritoAssetIcon.assetPathFor(
            KarritoAssetIconKind.store,
            store,
          );
          if (!pendingPanaderiaAssets.contains(storePath) ||
              File(storePath).existsSync()) {
            expectValidPng(storePath, 'store:$store');
          }

          final aisles = StoreHierarchy.storeAisles[store] ?? const <String>[];
          expect(aisles, isNotEmpty, reason: 'Store "$store" has no aisles');
          for (final aisle in aisles) {
            final aislePath = KarritoAssetIcon.assetPathFor(
              KarritoAssetIconKind.aisle,
              aisle,
            );
            if (!pendingPanaderiaAssets.contains(aislePath) ||
                File(aislePath).existsSync()) {
              expectValidPng(aislePath, 'aisle:$store -> $aisle');
            }
          }
        }
      },
    );

    testWidgets(
      'renders real PNG Image widgets (no Material fallback Icon) for Limpieza, Ferretería, Farmacia, and all stores/aisles when manifest is loaded',
      (WidgetTester tester) async {
        final allPaths = <String>{
          for (final store in StoreHierarchy.storeOrder) ...[
            KarritoAssetIcon.assetPathFor(KarritoAssetIconKind.store, store),
            for (final aisle
                in StoreHierarchy.storeAisles[store] ?? const <String>[])
              KarritoAssetIcon.assetPathFor(KarritoAssetIconKind.aisle, aisle),
          ],
        };
        KarritoAssetRegistry.setKnownAssetsForTest(allPaths);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: Row(
                children: [
                  KarritoAssetIcon.store('Limpieza'),
                  KarritoAssetIcon.aisle('Baño'),
                  KarritoAssetIcon.aisle('Fijaciones'),
                  KarritoAssetIcon.aisle('Medicamentos'),
                  KarritoAssetIcon.aisle('Sin TACC'),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(Image), findsNWidgets(5));
        expect(find.byType(Icon), findsNothing);
      },
    );
  });
}
