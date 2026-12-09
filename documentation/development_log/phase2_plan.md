# Aşama 2 — Paralel çalışma planı ve dosya sahipliği

Bölge, `scripts/world/regions/downtown_region.gd` içindeki bir hat (pipeline) ile kurulur. Bu dosyanın sahibi koordinatördür.
Her adım, ortak bir `RegionBuildContext` (`scripts/world/region_build_context.gd`) alır:

1. `StreetNetworkBuilder.build` → yollar, kavşaklar, bağlantı kolları
2. `BlockPlanner.plan` → hücreler, imar (`cell.zone`), parseller
3. `BuildingFactory.build_lot` → binalar
4. Özel imar alanları: `ParkingLotBuilder` (parking), `ParkBuilder` (park), `PlazaBuilder` (plaza)
5. `RoadFurnitureBuilder.build` → trafik ışıkları, levhalar; ardından `StreetPropScatterer.scatter`
6. `BoundaryBuilder` → harita sınırı
7. `MeshBatcher.build` → toplu çizim (street / building / prop / vegetation)
8. `CityLightingBuilder.build` → `ctx.light_points` kayıtlarından ışıklar

## Sahiplik (bir dosyayı yalnızca sahibi değiştirir)

| Ajan | Sahip olduğu dosyalar |
|---|---|
| Koordinatör | `scripts/world/regions/**`, `scripts/world/region_build_context.gd`, `scripts/world/region_root.gd`, `data/regions/**`, `systems/**`, `scripts/main/**`, `scripts/player/**`, `scripts/vehicles/**`, `scripts/ui/**`, `scripts/tests/gameplay_smoke_test.gd`, README, `documentation/asset_licenses/ASSETS.md` |
| 1 City Architect | `scripts/buildings/**`, `assets/buildings/**` (kit dosyaları değiştirilmez, yeni klasör eklenir), `data/city/buildings.json` |
| 2 Road Engineer | `scripts/world/builders/street_network_builder.gd`, `scripts/world/builders/block_planner.gd`, `scripts/world/roads/**`, `assets/roads/**`, `data/city/roads.json` |
| 3 Environment Artist | `scripts/world/builders/street_prop_scatterer.gd`, `park_builder.gd`, `plaza_builder.gd`, `assets/props/**`, `assets/vegetation/**`, `data/city/props.json` |
| 4 Material Specialist | `scripts/world/materials/**`, `scripts/world/kit_library.gd`, `assets/textures/**`, `assets/materials/**` (`fake_interior.gdshader` hariç), `data/city/materials.json` |
| 5 City Lighting | `scripts/environment/**`, `scenes/environment/**`, `assets/materials/shaders/fake_interior.gdshader`, `project.godot` içindeki `[shader_globals]`, `data/city/lighting.json` |
| 6 Performance | `scripts/world/mesh_batcher.gd`, `scripts/world/static_collision_builder.gd`, `scripts/tests/perf_*`, `scenes/tests/perf_*`, `project.godot` içindeki `[rendering]` |

## Ortak sözleşmeler
- Koordinat sistemi değişmez: X doğu, Z güney, 1 birim = 1 m. Downtown sınırları ±111 m'dir.
- `ctx.reserve(rect, owner)` / `ctx.is_reserved(p)`: zemin alanı ayırma. Prop ve bitki yerleştirme ayrılmış alanlardan kaçınır.
- `ctx.add_light(position, kind, color, energy, range, direction)`: ışık kaynağı kaydı. Kayıt sokak lambası, trafik ışığı, tabela gibi sistemlerden gelir.
  Gerçek `Light3D` düğümlerini yalnızca `CityLightingBuilder` oluşturur.
- `MaterialLibrary.get_material(id)`: kodla üretilen geometri için ortak materyaller. Tanınmayan id'lerde nötr bir yedek materyal döner.
- Global shader parametresi `city_night` (0 = gündüz, 1 = gece). Lighting ajanı sürer; gece pencere ışıkları ve emissive materyaller bu değeri okur.
- Her ajan kendi notlarını `documentation/development_log/phase2_<ajan>.md` dosyasına, lisans kayıtlarını `documentation/asset_licenses/phase2_<ajan>.md` dosyasına yazar.
- Testler: `godot --headless --path . -- --autotest --no-mouse-capture` (21 kontrol) geçmeye devam etmelidir.

## Uygulama notu (sonradan eklendi)
Paralel ajanlar araştırma aşamasında hesap kullanım limitine takıldı. Plan ve sahiplik sınırları korunarak işler koordinatör
tarafından sırayla tamamlandı. Ayrıntılar: `2026-12-09_asama2.md`.
