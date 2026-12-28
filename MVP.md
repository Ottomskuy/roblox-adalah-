# MVP Roadmap — One More Lawn (Adaptasi Roblox)

Dokumen cakupan minimum (*Minimum Viable Product*) untuk menjaga pengembangan tetap fokus dan terukur per sprint.

---

## Sprint 1-1-1: The Ugly Prototype (Status: SELESAI — Playtest #3 Lolos)

**Target:** Rumus **1-1-1** (1 Pemain Solo, 1 Area Kecil `Map_Prolog`, 1 Mesin `Ride-on Mower` greybox) dengan *core mowing loop* yang sudah terasa *satisfying* dan stabil 60 FPS.

### Checklist Selesai
- [x] Pencahayaan *Golden Hour* & Greybox `Workspace.Map_Prolog` (`LawnSurface` 60×1×60, rumah, pagar, `Sidewalk`, `SidewalkRamp`, pohon, batu, `GardenGnome`).
- [x] Rig fisik `Workspace.Mower` (4 roda `HingeConstraint`, diferensial belakang, `SlideHull` licin `Friction = 0`, `CollisionGroups` anti-nyangkut pagar, `MotorMaxTorque = 7500`, tuning `Friction` roda `0.3` / `0.9`).
- [x] Setup Rojo (`default.project.json` aman tanpa memetakan `Workspace`/`Lighting`) & kode `--!strict`.
- [x] Sistem grid rumput server-authoritative berbasis Luau `buffer` + batch delta (`GrassGridServer`, `GrassGridCodec`) + filter otomatis sel *non-cuttable* (`STATE_BLOCKED = 2`) + pemotongan OBB penuh `BladeDeck`.
- [x] Visual rumput 3D ringan + `EditableImage` *stripes* + partikel `GrassParticles` + deteksi `Sidewalk`.
- [x] Kontrol manual: `Hold [E]` starter mesin, `[F]` pisau, `[H]` Kacamata Baca Pak Tua (highlight sisa rumput 3 detik).
- [x] Kamera utama **First-Person POV** (`BindToRenderStep`, avatar 100% tersembunyi, *Clamped Free-Look*, *Look-to-Apex*, *Horizon Lock* 80%, FOV 82°, crosshair & raycast 4 komponen dashboard mode `Include`) + opsi toggle **Third-Person (`[V]`)**.
- [x] HUD minimalis (status mesin, persentase coverage, banner `LAWN COMPLETE!` di 95%+).

---

## Sprint 1-1-2: Core Loop Lengkap (Status: BERIKUTNYA)

**Target:** Melengkapi satu *gameplay loop* utuh di `Map_Prolog` sebelum masuk ke tahap *polishing* aset 3D dan *multiplayer co-op*.

### Kandidat Pekerjaan (Prioritas Fleksibel Sesuai Temuan Playtest #3)
- [ ] **Bugfix & Tuning Playtest #3:** Membereskan temuan bug atau *feel* berkendara/kamera dari pengujian rekan tim.
- [ ] **Sistem Bensin & Jeriken Manual:** Konsumsi `Mower.Fuel` saat mesin menyala dan tampilkan levelnya lewat gauge diegetic di mower. Pemain mengambil `FuelCan`, menuang ke `FuelCap`, dan mengisi ulang jeriken di `FuelRefillStation`. Jeriken dimulai dengan `CurrentFuel = 100` dari `MaxFuel = 100`.
- [ ] **Alat Strimmer (Pemotong Jinjing):** Pemain mengambil `StrimmerPickup` untuk menggunakan `StrimmerTool` saat berjalan kaki, terutama untuk tepian sempit dan area di sekitar rintangan. Partikel trim hijau tersedia dalam keadaan nonaktif sebagai efek pemotongan.
- [ ] **Feedback Trotoar & Audio Dasar:** Efek percikan api saat pisau menyala di atas `Sidewalk`, SFX mesin/starter/ASMR rumput, dan spatial audio 3D pada `RadioBox` (`[R]`).
- [ ] **UI Struk Tagihan (*The Receipt*):** Ringkasan akhir misi (persentase bersih, status `GardenGnome` tertabrak/aman, komentar klien, tombol ulang).

### Setup Adegan Sprint 1-1-2
- `Workspace.Map_Prolog` menyediakan `FuelCan`, `FuelRefillStation`, dan `StrimmerPickup` di dekat tembok sesuai posisi pada [SCENE_MANIFEST.md](./SCENE_MANIFEST.md).
- `Workspace.Mower` memiliki gauge bensin diegetic (`FuelGaugeBg` dan `FuelGaugeFill`) serta `FuelCap` yang dipindahkan ke lokasi baru.
- Aset tool untuk diberikan saat gameplay disimpan di `ReplicatedStorage.StudioAssets` sebagai `FuelCanTool` dan `StrimmerTool`; tool dipisahkan dari model pickup/stasiun di adegan.

---

## Tahap Lanjutan (Pasca MVP Prolog)

- **Sprint 1-2 (Visual & Audio Polish):** Penggantian aset *greybox* menjadi model 3D *stylized low-poly*, *viewmodel* tangan saat jalan kaki, dan dukungan tombol kontrol Mobile/Console.
- **Sprint 1-3 (Co-op 1–6 Pemain):** Uji sinkronisasi grid rumput multiplayer, *soft physics* tabrakan antar mower, radio 3D antar pemain, dan *Post-Game Awards*.
- **Sprint 2+ (Campaign & Bengkel):** Job 1 (Halaman Tetangga), Job 2 (Lapangan Golf), Job 3 (Pulau Pernikahan), dan toko kosmetik Pak Tua.