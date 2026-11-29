import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karrito_app/core/constants/store_hierarchy.dart';
import 'package:karrito_app/core/theme/app_theme.dart';
import 'package:karrito_app/core/theme/store_visuals.dart';
import 'package:karrito_app/ui/widgets/karrito_asset_icon.dart';

void main() {
  group('StoreHierarchy canonical categories & Limpieza separation', () {
    test(
      'contains all 12 canonical stores with Limpieza and Otros / Varios last',
      () {
        expect(StoreHierarchy.storeOrder, hasLength(12));
        expect(StoreHierarchy.storeOrder.first, 'Supermercado');
        expect(StoreHierarchy.storeOrder[1], 'Limpieza');
        expect(StoreHierarchy.storeOrder.last, StoreHierarchy.fallbackStore);
        expect(
          StoreHierarchy.storeOrder,
          containsAll(<String>[
            'Supermercado',
            'Limpieza',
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
  });
}
