# SCENE_MANIFEST — One More Lawn (Sprint 1-1-1, Revisi Pasca Playtest #3)

Dokumen ini mencatat struktur eksak Instance, Constraint, `CollisionGroup`, ukuran/posisi, dan `Attribute` aktual yang berada di Roblox Studio.  
**Orientasi:** Depan mower dan arah maju = `-Z`. Permukaan atas rumput dan trotoar = `Y = 1.0`.  
**Backup sebelum revisi fisika:** `ServerStorage.Backup_PreFix1` (berisi `Mower` dan `Map_Prolog` versi awal).

---

## 1. Hierarki `Workspace.Map_Prolog` (Folder)

- `LawnSurface` (`Part`, Anchored = true)
- `Sidewalk` (`Part`, Anchored = true)
- `SidewalkRamp` (`WedgePart`, Anchored = true)
- `LawnBorder` (`Folder`): `Border_Left`, `Border_Right`, `Border_Back`, `Border_Front`
- `House_PakTua` (`Model`): `HouseBody`, `RoofFront`, `RoofBack`, `Door`, `Window_L`, `Window_R`, `Porch`
- `Fence` (`Model`):
  - `Left_Rail1-2`, `Left_Post0-11`, `Collider_Left`
  - `Right_Rail1-2`, `Right_Post0-11`, `Collider_Right`
  - `BackL_Rail1-2`, `BackL_Post0-4`, `Collider_BackL`
  - `BackR_Rail1-2`, `BackR_Post0-4`, `Collider_BackR`
  - `FrontL_Rail1-2`, `FrontL_Post0-4`, `Collider_FrontL`
  - `FrontR_Rail1-2`, `FrontR_Post0-4`, `Collider_FrontR`
  - *(Catatan: seluruh tiang & rail visual pagar memiliki `CanCollide = false`; tabrakan ditangani balok `Collider_*` yang rata & mulus.)*
- `BoxTree` (`Model`): `Trunk`, `Leaves`
- `GardenRock` (`Part`)
- `GardenGnome` (`Model`, `Anchored = false`): `Head`, `Beard`, `Hat`

---

## 2. Hierarki `Workspace.Mower` (Model, `PrimaryPart = Chassis`)

- `Chassis` (`Part`, `RootPriority = 127`, `CanCollide = false`, density `0.7`)
  - Berisi Attachment & HingeConstraint: `Hinge_Wheel_RL`, `Hinge_Wheel_RR`, `Hinge_Wheel_FL`, `Hinge_Wheel_FR`, `Steer_FL`, `Steer_FR`
- `DriveSeat` (`VehicleSeat`)
- Visual bodi (`CanCollide = false`): `SeatBack`, `Hood`, `FrontGrille`, `RearBox`, `DashPanel`, `SteeringColumn`
- `SteeringWheel` (transparan) → anak: `Rim1` s/d `Rim12`, `SpokeSide`, `SpokeDown`
- Komponen Dashboard Diegetic (di-weld ke `Chassis`, target raycast `Include`):
  - `IgnitionKey`
  - `BladeLever`
  - `RadioBox`
  - `FuelCap`
- `BladeDeck` (`Part`, `CanCollide = false`, di-weld ke `Chassis`)
- `GrassChute` (`Part`) → `ChuteAttachment` (`Attachment`) → `GrassParticles` (`ParticleEmitter`, default `Enabled = false`)
- `FirstPersonCamRef` (`Part`, transparan, `CanCollide = false`, di-weld ke `Chassis`)
- `SlideHull` (bumper anti-nyangkut, `Friction = 0`, `FrictionWeight = 100`, `Elasticity = 0.05`) → anak: `SlideSide_L`, `SlideSide_R`, `SlideCorner_FL`, `SlideCorner_FR`, `SlideCorner_RL`, `SlideCorner_RR`
- `Ballast` (`Part`, density `8`, untuk menurunkan titik berat / Center of Mass)
- Roda & Knuckle: `Wheel_RL`, `Wheel_RR`, `Wheel_FL`, `Wheel_FR`, `Knuckle_FL`, `Knuckle_FR`

---

## 3. `Lighting`

- `ClockTime = 17.1`, `Brightness = 2.6` (suasana *Golden Hour* sore keemasan).
- `Atmosphere` hangat.
- `ColorCorrectionEffect` bernama `GoldenHourCC`.
- `DepthOfField` dimatikan.

---

## 4. `CollisionGroups` (`PhysicsService`)

| CollisionGroup | Anggota |
| :--- | :--- |
| `MowerWheels` | `Wheel_RL`, `Wheel_RR`, `Wheel_FL`, `Wheel_FR` |
| `Walls` | Pagar (visual & `Collider_*`), `HouseBody`, `Door`, `Window_L`, `Window_R`, `BoxTree.Trunk`, `GardenRock` |
| `MowerHull` | `SlideHull` dan seluruh anaknya (`SlideSide_*`, `SlideCorner_*`) |

**Aturan Tabrakan:**
- `MowerWheels` **TIDAK** bertabrakan dengan `Walls`.
- `MowerHull` **TIDAK** bertabrakan dengan `MowerWheels`.
- `MowerWheels` tetap bertabrakan dengan `Default` (tanah, `LawnSurface`, `Sidewalk`, `SidewalkRamp`).

---

## 5. Ukuran & Posisi Utama

| Part | Size | Position (World) | Relatif ke `Chassis` |
| :--- | :--- | :--- | :--- |
| `LawnSurface` | `60, 1, 60` | `0, 0.5, -50` | — |
| `Collider_Left` / `Collider_Right` | `1, 4, 68` | `-33.5` dan `33.5, 3, -50` | — |
| `Collider_BackL` / `Collider_BackR` | `26, 4, 1` | `-21` dan `21, 3, -83.5` | — |
| `Collider_FrontL` / `Collider_FrontR` | `25, 4, 1` | `-21.5` dan `21.5, 3, -16.5` | — |
| `Sidewalk` | `72, 1, 6` | `0, 0.5, -13` | — |
| `SlideHull` (total) | `7, 0.9, 8.4` (radius sudut `1.5`) | — | `0, 0, 0` |
| `BladeDeck` | `5, 0.5, 2.3` | `0, 1.6, -28.25` (awal) | `0, -1, -0.25` |
| `FirstPersonCamRef` | `0.2, 0.2, 0.2` | `0, 6, -26.6` (awal) | `0, 3.4, 1.4` |

- **Margin rumput ke collider pagar:** `3` stud di semua sisi (gerbang depan & celah teras tetap terbuka).
- **Jangkauan geometri rumput:** `890 / 900` petak (`98.9%`), sisanya tertutup pohon dan batu (otomatis difilter sebagai `STATE_BLOCKED = 2` saat startup).

---

## 6. Attributes

| Objek | Attribute | Tipe | Nilai Awal / Keterangan |
| :--- | :--- | :--- | :--- |
| `LawnSurface` | `CellSize` | `number` | `2` |
| `LawnSurface` | `TargetCoverage` | `number` | `0.95` |
| `LawnSurface` | `Coverage` | `number` | *(Runtime — ditulis server)* |
| `LawnSurface` | `TargetReached` | `boolean` | *(Runtime — ditulis server)* |
| `Mower` | `EngineOn` | `boolean` | `false` |
| `Mower` | `BladeEngaged` | `boolean` | `false` |
| `Mower` | `Fuel` | `number` | `100` |
| `Mower` | `CutWidth` | `number` | `5` |
| `Mower` | `IsCutting` | `boolean` | *(Runtime — ditulis server untuk getaran mesin)* |

---

## 7. Catatan Fisika Aktual (Pasca Playtest #3)

- Massa rakitan chassis: `77.2`; titik berat `0.52` stud di bawah pusat `Chassis` (dibantu `Ballast`).
- Arah putaran: **Maju = `AngularVelocity` negatif**; **Belok kanan = `TargetAngle` negatif**.
- `MotorMaxTorque` roda penggerak: `7500`.
- **Friction Roda (sudah di-tuning di Studio):**
  - Roda depan (`Wheel_FL`, `Wheel_FR`): `Friction = 0.3`.
  - Roda belakang (`Wheel_RL`, `Wheel_RR`): `Friction = 0.9`.
- Diferensial roda belakang sudah aktif di `MowerController.luau`, sehingga mower meluncur mulus saat menabrak pagar miring.

---

## 8. Tambahan Sprint 1-1-2: Bensin & Strimmer (Target Setup)

**Satuan posisi:** studs `(X, Y, Z)`. Entri di bawah mencatat konfigurasi target untuk penambahan Sprint 1-1-2.

### `Workspace.Map_Prolog`

| Instance | Tipe / posisi awal | Properti / Attribute |
| :--- | :--- | :--- |
| `FuelCan` | `Model`, posisi `Handle = (5, 2.8, -85.4)` | `PrimaryPart = Handle`; anchored dan dapat bertabrakan; `MaxFuel = 100`, `CurrentFuel = 100` |
| `FuelRefillStation` | `Part` silinder (drum hijau), `(10, 1.2, -85.6)` | Anchored; dapat bertabrakan |
| `StrimmerPickup` | `Model`, posisi bagian kepala/cutter `(-3.8, 1.15, -85.8)`, bersandar ke tembok | `PrimaryPart = Shaft`; anchored dan dapat bertabrakan |

- Isi `FuelCan`: `Handle`, `Body`, `HandlePost_F`, `HandlePost_B`, `Nozzle`.
- Isi `StrimmerPickup`: `Shaft`, `Handle`, `SideGrip`, `MotorBox`, `CutterHead`.

### `Workspace.Mower`

| Part | Posisi awal | Size | Properti |
| :--- | :--- | :--- | :--- |
| `FuelGaugeBg` | `(0.5, 4.68, -28.9)` | `(0.72, 0.34, 0.08)` | Weld ke `Chassis`; `Massless = true`; `CanCollide = false` |
| `FuelGaugeFill` | `(0.5, 4.68, -28.84)` | `(0.62, 0.22, 0.04)` | Neon hijau; weld ke `Chassis`; `Massless = true`; `CanCollide = false`; `FullSizeX = 0.62` |
| `FuelCap` | `(1.15, 4.65, -30.6)` | Tetap seperti sebelumnya | Dipindah pada sumbu X dari `0.8` ke `1.15` |

### `ReplicatedStorage.StudioAssets`

Folder berisi template tool gameplay berikut:

| Tool | Isi | Properti / catatan |
| :--- | :--- | :--- |
| `FuelCanTool` | `Handle`, `Body`, `HandlePost_F`, `HandlePost_B`, `Nozzle` | Semua part `CanCollide = false`, `Massless = true`, dan di-weld ke `Handle` |
| `StrimmerTool` | `Handle`, `Shaft`, `CutterHead`, `MotorBox`, `SideGrip` | Semua part `CanCollide = false`, `Massless = true`, dan di-weld ke `Handle`; batang miring 40° ke bawah-depan |

- `StrimmerTool.CutterHead.TrimAttachment.TrimParticles`: partikel hijau, `Enabled = false`.
