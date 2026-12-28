#### File 3: `AGENTS.md`
```markdown
# AGENTS.md — Panduan & Aturan AI Coding Assistant (One More Lawn)

Dokumen ini adalah aturan wajib bagi seluruh AI coding assistant (Antigravity, Claude Code, Cursor, dll.) serta programmer yang mengerjakan kode Luau pada proyek **One More Lawn (Adaptasi Roblox)**.

---

## 1. Aturan Arsitektur Dual-Agent (Anti-Konflik Rojo vs Studio)

1. **Batas Wilayah Kerja:**
   - **Folder Lokal + Rojo (Ranah AI Coding):** HANYA membuat dan mengedit file `.luau` di `src/shared`, `src/server`, dan `src/client`.
   - **Roblox Studio (`Workspace` & `Lighting`):** Dikelola terpisah di Roblox Studio (manual atau via Roblox MCP). **JANGAN** mengubah Instance di `Workspace` atau `Lighting` melalui `default.project.json`.
2. **Konfigurasi `default.project.json`:**
   - Hanya memetakan `ReplicatedStorage.Shared`, `ServerScriptService.Server`, dan `StarterPlayer.StarterPlayerScripts.Client`.
   - Pertahankan `"$ignoreUnknownInstances": true` agar objek buatan Studio tidak pernah tertimpa atau terhapus saat sync Rojo.
3. **Sumber Kebenaran Path Objek (`SCENE_MANIFEST.md`):**
   - Selalu rujuk `@SCENE_MANIFEST.md` untuk nama eksak Model, Part, Constraint, `CollisionGroup`, dan `Attribute` di Studio.
   - Hindari *hardcode* angka posisi/ukuran map jika sudah tersedia sebagai properti atau `Attribute` di Studio (baca secara dinamis dari `LawnSurface` / `Mower`) agar tidak memicu `Infinite yield possible`.

---

## 2. Standar Pemrograman Luau

- **Strict Typing Wajib:** Setiap file `.luau` harus diawali dengan `--!strict` dan bebas error tipe maupun warning di Output Roblox Studio.
- **Modular & Terpisah Jelas:**
  - `src/shared/`: Konstanta konfigurasi (`Config.luau`), codec data (`GrassGridCodec.luau`), dan utilitas murni.
  - `src/server/`: *Server-authoritative* untuk state grid rumput (`GrassGridServer.luau`), validasi pemotongan, `NetworkOwnership`, `EngineOn`, `BladeEngaged`, bensin, dan skor/denda (`MowerServer.luau`).
  - `src/client/`: Rendering visual ringan (`GrassGridRenderer.luau`), kamera, kontrol input, *raycast* dashboard (`MowerController.luau`), dan UI minimalis (`HUD.luau`).
- **Optimasi Performa & Jaringan (Target 60 FPS & Siap Co-op 1–6 Pemain):**
  - State grid rumput disimpan menggunakan Luau `buffer` (2 byte/sel) dan disinkronkan secara **batch/delta** berkala (misal tiap `0.1` detik), **BUKAN** 1 `RemoteEvent` per sel.
  - Rendering rumput 3D & *EditableImage stripes* berjalan di sisi client.
  - Gunakan `task.wait()`, `task.spawn()`, `task.delay()` (bukan `wait()`), dan bersihkan semua `RBXScriptConnection` untuk mencegah *memory leak*.
- **Standar Kamera & Interaksi First-Person:**
  - Pembaruan `Camera.CFrame` saat duduk di `DriveSeat` wajib menggunakan `RunService:BindToRenderStep("MowerCamera", Enum.RenderPriority.Camera.Value + 1, ...)` untuk mencegah *jitter*.
  - Mode utama adalah **First-Person POV** (avatar 100% tersembunyi via `LocalTransparencyModifier = 1`, `MouseBehavior = LockCenter`, `MouseIconEnabled = false`), dengan dukungan toggle **Third-Person (`[V]`)** yang mengembalikan `CameraType = Custom`, FOV `70`, kursor, dan visibilitas avatar.
  - Raycast interaksi dashboard wajib memakai `Enum.RaycastFilterType.Include` yang hanya menargetkan part dashboard (`IgnitionKey`, `BladeLever`, `RadioBox`, `FuelCap`) agar tidak terblokir oleh avatar maupun `SlideHull`.
- **Fisika Kendaraan (`HingeConstraint`):**
  - Atur `NetworkOwnership` pada `Chassis` ke pemain yang duduk di `DriveSeat`, dan kembalikan ke `nil` (server) saat pemain turun.
  - Paksa `AngularVelocity = 0` pada roda penggerak saat `EngineOn == false` atau saat kursi kosong.
  - Pertahankan rumus diferensial roda belakang (`k = math.tan(math.rad(targetSteerAngle)) * 0.5`) pada `Hinge_Wheel_RL` (`1 - k`) dan `Hinge_Wheel_RR` (`1 + k`).

---

## 3. Prinsip Desain (Design Guardrails)

- **Anti-Tycoon:**
  - DILARANG menambahkan angka uang melayang (*floating cash popups*), tombol warna-warni *click-to-upgrade*, *pet multiplier*, *rebirth*, atau *upgrade* OP yang menghilangkan rasa "mesin tua yang manual & rewel".
  - HUD harus minimalis dan memprioritaskan *diegetic feedback* (interaksi langsung pada komponen 3D di mesin).
- **Adaptasi Ramah Roblox (Kid-Safe Comedy):**
  - Tidak ada referensi alkohol/rokok. Gunakan **Kopi Saset / Soda Jadul** (*caffeine rush* + goyangan kamera halus), asap knalpot kartun, dan audio gerutuan *mumble/grumble* non-verbal.

---

## 4. Checklist Sebelum Menyelesaikan Tugas

1. Pastikan semua file lolos `--!strict` dan tidak ada path objek yang menyimpang dari `SCENE_MANIFEST.md`.
2. Pastikan tidak ada perubahan yang merusak `default.project.json` atau menambah mapping `Workspace`/`Lighting`.
3. Berikan ringkasan file yang diubah beserta checklist pengujian singkat di Play Mode.

---

## 5. Protokol Anti-Bug & Verifikasi Wajib (Definition of Done)

### Satu Jalur Sinkronisasi (Anti Split-Brain)

- Jangan pernah membiarkan file di `src/` berbeda dari script aktif yang digunakan di Roblox Studio.
- Jika menggunakan Roblox Studio MCP untuk menyinkronkan script, lakukan *overwrite* pada script yang sudah ada. Jangan membuat Instance script baru jika modul dengan nama yang sama sudah tersedia.
- Setelah sinkronisasi, periksa `ReplicatedStorage.Shared`, `ServerScriptService.Server`, dan `StarterPlayer.StarterPlayerScripts.Client` untuk memastikan tidak ada modul duplikat.

### Self-Check Otomatis Sebelum Melapor "Selesai"

- Sebelum menutup tugas, jalankan audit singkat melalui Roblox Studio MCP menggunakan `execute_luau` dan `get_console_output`.
- Audit wajib memastikan:
  1. Setiap modul yang diharapkan hadir tepat satu kali; tidak ada modul yang hilang atau duplikat.
  2. Script aktif di Studio cocok dengan versi terbaru di `src/`.
  3. Output tidak berisi error merah maupun peringatan `Infinite yield`.
  4. Semua mower di `Workspace` yang bertag `"Mower"` terdaftar; `MowerTemplate` di `ReplicatedStorage` tidak ikut didaftarkan.
  5. Rantai audio `AudioController` tetap utuh: `AudioListener` → `Wire` → `AudioDeviceOutput`, termasuk koneksinya ke rig mower.
  6. `ResetRound` dapat dijalankan tanpa error.
- Jika salah satu pemeriksaan gagal atau Roblox Studio MCP tidak tersedia, laporkan dengan jelas sebagai belum terverifikasi; jangan mengklaim tugas selesai/lolos verifikasi.

### Aturan Sentuh Minimal (Anti-Regresi)

- Saat menambah fitur baru, jangan mengubah logika `AudioController`, `GrassGridServer`, atau fisika `HingeConstraint`, kecuali perubahan itu memang diminta dalam tugas.
- Jika refactor menyentuh lebih dari dua file, periksa ulang seluruh pemanggil fungsi di `src/`, termasuk `require` dan argumennya.