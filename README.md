# Zach's Service Station — Auto Farm, QoL & Utility

Script Lua/Luau berbasis **Rayfield UI** untuk game Roblox *Zach's Service Station*. Seluruh logika otomatisasi terintegrasi langsung dengan 7 modul internal game asli (`ProductHandler`, `FuelHandler`, `JanitorHandler`, `DeliveryAndHandling`, `CrankController`, `Paycheck` / `TimePayout`, dan `ShopZone` / `StatHolder`), sehingga bekerja presisi sesuai state server, aman dari deteksi anti-cheat honeypot maupun `ExploitFlags`, serta mendukung pengecekan sintaks Lua 5.4 + suite unit test mock offline (`verify_zach.lua`).

---

## Cara Menjalankan (Quick Start)

Jalankan loader di bawah ini melalui executor Roblox Anda:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/RizxxDev/zach-service-station/main/zach_service_station.lua"))()
```

- Pengaturan toggle, slider, dan keybind otomatis disimpan oleh Rayfield `ConfigurationSaving` ke `ZachServiceStation/MainConfig`.
- Untuk menghentikan seluruh loop, memulihkan `HoldDuration` prompt asli, memutus semua listener (`Heartbeat`, `OnClientEvent`, `DescendantAdded`, dll.), menghentikan sesi kasir aktif milik script, dan mereset `WalkSpeed`, klik tombol **Delete GUI (Full Cleanup)** di tab **Settings & Debug**.

---

## Daftar Fitur & Kontrol UI (5 Tab)

### 1. Tab `Checkout`
| Kontrol | Flag | Default | Fungsi |
|---|---|---|---|
| **Status & Statistik** | — | `Standby` | Menampilkan status live serta counter `Checkout`, `Pump`, `Clean`, `Restock`, `Crank`, `Thief`, `Paycheck`, `Orders`, dan `Total`. |
| **Reset Counter** | — | — | Mereset semua angka statistik di UI ke `0`. |
| **Auto Cashier (Teleport + Auto Scan + Auto Exit)** | `AutoCashierToggle` | `false` | Menunggu customer valid di kasir (`CollectionService` tag `"Checkout"`), teleport ke `Root.WorkPosition`, memicu `StartScanning`, auto-hit minigame tepat di hit window, dan otomatis `StopScanning` setelah kasir kosong. |
| **Idle Exit Delay** | `CheckoutIdleExitSlider` | `1.5 sec` (`0.5–5`) | Lama jeda menunggu setelah server mengirim event resmi `"Idle"` sebelum memanggil `StopScanning` (mencegah keluar-masuk saat customer berikutnya menaruh barang). |

### 2. Tab `Station Auto`
| Kontrol | Flag | Default | Fungsi |
|---|---|---|---|
| **Auto Teleport** | `AutoTeleportToggle` | `true` | Jika `true`, karakter teleport ke posisi kerja tiap target; jika `false`, hanya mengerjakan prompt yang sudah berada dalam jangkauan. |
| **Station Action Delay** | `StationDelaySlider` | `0.35 sec` (`0–3`) | Jeda antar aksi tugas stasiun (pompa bensin, bersih-bersih, restock). |
| **Auto Pump Gas** | `AutoPumpToggle` | `false` | Memprioritaskan `FinishFuel` lalu `Refuel` dengan validasi pompa (`Broken`, `PowerEnabled`, `PowerPowered`) dan kecukupan `Workspace.Dynamic.FuelTanks`. |
| **Auto Repair Pump** | `AutoRepairPumpToggle` | `false` | Memperbaiki pompa bensin yang `Broken == true` via `ProximityPoint.RepairPump`. |
| **Auto Wash Windshield** | `AutoWindshieldToggle` | `false` | Mengambil `CleaningKit` otomatis jika belum membawa kit, lalu membersihkan kaca mobil (`CleanWindshield`). |
| **Auto Clean, Trash & Dumpster** | `AutoCleanToggle` | `false` | Mengosongkan `TrashBin` (`State >= 0.2`), membuang sampah (`CarryingTrash`) ke `Dumpster`, dan membersihkan noda (`Mud Pile`, `Puddle`, `Dirt Stain`, `Dirty Window`, `Clean Solar Panel`, `Customer Toilet/Sink/Mirror`) sesuai ambang aman server. |
| **Auto Restock Rak (2-Tahap)** | `AutoRestockToggle` | `false` | Mengambil `StorageBox`/`DeliveryBox` sesuai kebutuhan rak (`^Valid_` `Amount < Max`), memanggil `PlaceAtShelf`, dan **otomatis memainkan minigame konveyor** bila player tidak punya gamepass *Avoid Minigames* (`Bypass == false`) — otomatis nonaktif jika `Bypass == true`. |
| **Auto Stop Thief (Tangkap Pencuri)** | `AutoStopThiefToggle` | `false` | Mendeteksi customer dengan `Stealing == true` di `Workspace.Misc.Customers` dan memicu `StopThief`. |
| **Auto Perfect Crank (Minigame)** | `AutoCrankMinigameToggle` | `false` | Auto-tap tepat di zona hijau Crank Generator (`CrankGenerator` `Protocol = 4`) menggunakan `RunService.Heartbeat`. |
| **Auto Start Crank (Saat Listrik Rendah)** | `AutoStartCrankToggle` | `false` | Menuju generator (prioritas `FuelStorage_Cranker_Upgraded`) saat rasio listrik di bawah threshold dan `Stamina >= 25`. |
| **Crank Power Threshold** | `CrankThresholdSlider` | `80%` (`10–95%`) | Persentase listrik minimal sebelum `Auto Start Crank` aktif. |

### 3. Tab `Shop & Stock`
Menjalankan **Auto Buy Stock, Diskon, Budgeting & Proyeksi Profit 1 Shift** secara **pasif di background** (tanpa memutus sesi Kasir, Restock, Crank, atau tugas stasiun).

| Seksi / Kontrol | Flag | Default | Fungsi |
|---|---|---|---|
| **Proyeksi Profit & Bills (1 Shift)** | — | Live | Menampilkan Hari & Jam in-game, status kas (`AMAN` / `TIPIS` / `DEFISIT BILLS`), Saldo Station & Wallet, `Est. Bills` + buffer, Kas Bebas, Limit Siklus, Order Shift (`Total Belanja` → `Est. Omzet` & `Est. Laba Kotor` + `% ROI`), serta `Kas Pasca-Bills` & `Proyeksi Net Shift` (auto-reset saat berganti hari). |
| **Status Auto Buy Stock** | — | — | Ringkasan order terakhir atau status skip/backoff (`4s` sukses / `8s` gagal). |
| **Cek & Beli Stock Sekarang** / **Reset Proyeksi Shift** | — | Button | Pemicu evaluasi order langsung 1x atau reset kalkulasi proyeksi shift manual. |
| **Auto Buy Low Stock (Gudang Menipis)** | `AutoBuyLowStockToggle` | `false` | Membeli produk `Unlocked` sesuai filter saat `(StoredQuantity + IncomingStock) <= Trigger Low Stock`. |
| **Trigger Low Stock** | `AutoBuyLowStockPctSlider` | `25%` (`0–80%`) | Ambang stok efektif pemicu beli otomatis. |
| **Target Isi Low Stock (Toko/Garage)** | `AutoBuyTargetFillLowSlider` | `50%` (`20–100%`) | Target isi **secukupnya** untuk `General` & `Garage` agar kas tidak terkuras penuh (**khusus `Fuel` selalu mengisi 100% full stock**). |
| **Auto Buy Diskon (Otomatis)** | `AutoBuyDiscountToggle` | `false` | Membeli item `Discount >= Minimal Diskon %` (anti-markup `Discount < 0`: dilewati selama stok > `0`). |
| **Minimal Diskon %** | `AutoBuyMinDiscountSlider` | `15%` (`5–60%`) | Potongan harga minimal dari toko pemasok untuk memicu order diskon. |
| **Target Isi Diskon (Toko/Garage)** | `AutoBuyTargetFillDiscountSlider` | `60%` (`20–100%`) | Target isi barang diskon untuk `General` & `Garage` (`Fuel` tetap 100%). |
| **Filter Kategori Produk** | `AutoBuyCatGeneralToggle` (`true`), `AutoBuyCatFuelToggle` (`true`), `AutoBuyCatGarageToggle` (`false`) | `General` & `Fuel` ON | Mengaktifkan kategori yang dikelola (`Electricity` `Hidden` otomatis dilewati). |
| **Max Belanja per Siklus (% Kas Bebas)** | `AutoBuyMaxCyclePctSlider` | `60%` (`10–100%`) | Plafon maksimal belanja sekali order dari `Kas Bebas = min(SpendLimit, Saldo - BillsReserve - ReserveMoney)`. |
| **Alokasi Budget per Pos** | `AutoBuyBudgetGeneralSlider` (`40%`), `AutoBuyBudgetFuelSlider` (`35%`), `AutoBuyBudgetDiscountSlider` (`15%`), `AutoBuyBudgetGarageSlider` (`10%`) | `40/35/15/10%` | Membagi limit siklus antar pos (otomatis dinormalisasi jika pos tidak aktif). **Pos Diskon ketat `<= capDiscount`**, sedangkan sisa pos non-diskon (misal `Fuel` penuh) bisa di-rollover ke pos `Fuel`/`General`/`Garage` lain yang butuh. |
| **Sumber Dana Pembelian** | `AutoBuyPaymentDropdown` | `Station Only` | Pilih `Station Only`, `Auto (Station -> Wallet)`, atau `Wallet Only`. |
| **Quick Delivery** | `AutoBuyQuickDeliveryToggle` | `false` | Pengiriman cepat dengan tambahan biaya ekspres. |
| **Buffer Cadangan Est. Bills** | `AutoBuyBillsBufferSlider` | `120%` (`100–200%`) | Menyisihkan cadangan `EstBills * Buffer%` sepanjang shift (tidak menunggu jam 21:00). |
| **Reserve Money (Batas Kas Aman)** | `AutoBuyReserveSlider` | `$50` (`$0–$1000`) | Saldo minimal tambahan yang tidak boleh terpakai untuk belanja stok. |

### 4. Tab `Player & ESP`
| Kontrol | Flag | Default | Fungsi |
|---|---|---|---|
| **WalkSpeed** | `SpeedSlider` | `16` (`16–200`) | Mengatur kecepatan jalan karakter (otomatis diterapkan ulang saat respawn). |
| **Instant ProximityPrompt** | `PromptToggle` | `false` | Mengubah `HoldDuration` semua `ProximityPrompt` di `Workspace` menjadi `0` secara inkremental dan memulihkan durasi asli saat dimatikan. |
| **Anti-AFK** | `AntiAfkToggle` | `true` | Mencegah kick idle Roblox melalui `VirtualUser:ClickButton2`. |
| **Auto Drink BloxBull (Stamina)** | `AutoBloxBullToggle` | `false` | **Prioritas Darurat (Priority 0)**: begitu `Stamina <= BloxBullMinStamina` dan stok vendor tersedia, langsung menghentikan Checkout/Crank aktif, membuang sampah yang sedang dipegang, lalu minum BloxBull sebelum kembali bekerja. |
| **BloxBull Stamina Threshold** | `BloxBullStaminaSlider` | `25` (`10–80`) | Batas stamina pemicu **Auto Drink BloxBull**. |
| **Auto Claim Paycheck** | `AutoClaimPaycheckToggle` | `false` | Otomatis mengklaim gaji playtime (`TimePayout` / `Paycheck`) di background tanpa mengganggu Checkout atau Crank (mengabaikan `Daily Wage`, menghormati `TimePayout_Eligible` dan backoff `5s`). |
| **Aktifkan ESP Highlight** | `EspMasterToggle` | `false` | Master toggle untuk Visual ESP (dibatasi maksimal **25 Highlight** terdekat). |
| **Filter ESP Kategori** | `EspCheckoutToggle`, `EspPumpToggle`, `EspCleanToggle`, `EspRestockToggle` | Semua `true` | Hijau (`Checkout`), Oranye (`Pump`), Merah (`Clean`/`TrashBin`/`Dumpster`/`Windshield`/`Thief`), Biru (`Restock` Rak & Box). |

### 5. Tab `Settings & Debug`
- **Keybind `F` (`AutoCashierKeybind`)**: Toggle cepat **Auto Cashier**.
- **Keybind `G` (`PauseAllKeybind`)**: Pause / Resume seluruh loop Auto Farm (jika sedang auto-scan kasir, langsung kirim `StopScanning`).
- **Scan Semua ProximityPrompt Aktif**: Memindai seluruh prompt di `Workspace`, mengklasifikasikan kategori + jarak + path lengkap, mencetak detail ke Console `F9`, dan menyalin ke clipboard bila `setclipboard` tersedia.
- **Delete GUI (Full Cleanup)**: Menghentikan semua loop, memutus koneksi, membersihkan Highlight, memulihkan prompt & WalkSpeed, dan menghancurkan UI.

---

## Urutan Prioritas Scheduler

Saat karakter tidak dalam kondisi pause, transisi stasiun (`StaticTransitioning` / `Station_Renovating`), duduk, atau sibuk (`Cranking`, `ScanningItems`, `Anchored`, `PromptLocked`, `BUSY_TASK_LOCKS`), scheduler menjalankan prioritas dari atas ke bawah:

1. **Priority 0 — Urgent BloxBull**: Jika `Stamina <= BloxBullMinStamina` & vendor siap → putus sesi Checkout/Crank aktif → buang `CarryingTrash` ke `Dumpster` jika tangan penuh sampah → minum `BuyBloxBull`.
2. **Priority 0.25 — Hand-Free Trash Guard**: Jika membawa sampah (`CarryingTrash_Amount >= 2` atau tidak ada `TrashBin` siap ambil) → buang ke `Dumpster`.
3. **Priority 0.5 — Auto Stop Thief**: Tangkap customer yang sedang `Stealing == true`.
4. **Priority 1 — Auto Cashier**: Hanya masuk kasir jika ada customer & item valid menunggu; terkunci aman sampai server mengirim event resmi `"Idle"` + `Idle Exit Delay`.
5. **Priority 2 — FuelHandler**: `FinishFuel` → `Refuel` → `RepairPump` → `CleanWindshield`.
6. **Priority 3 — JanitorHandler**: `Clean` noda/fasilitas → `EmptyTrashbin` / `ThrowTrashbag`.
7. **Priority 4 — DeliveryAndHandling**: 2-tahap restock (`PickUp` Box → `BoxFunc:InvokeServer("PlaceAtShelf", ...)`).
8. **Priority 5 — Auto Start Crank**: Mulai Crank Generator saat listrik di bawah `CrankStartThreshold`.
9. **Free Standby**: Karakter dibiarkan bebas di posisi terakhir (tanpa teleport paksa ke koordinat kasir).

---

## Struktur Repository & Verifikasi Lokal

| File | Deskripsi |
|---|---|
| `zach_service_station.lua` | Script utama (Rayfield UI + seluruh integrasi handler game). |
| `README.md` | Panduan penggunaan, daftar kontrol UI, dan urutan prioritas scheduler. |
| `TECHNICAL_HANDOFF.md` | Dokumen spesifikasi teknis lengkap untuk melanjutkan pengembangan di conversation atau AI lain. |
| `verify_zach.lua` | Suite 17 unit test offline berbasis mock Roblox + audit statis simbol legacy. |

Jalankan perintah berikut secara lokal (memerlukan Lua 5.4):

```powershell
luac -p zach_service_station.lua; if ($LASTEXITCODE -eq 0) { Write-Output "SYNTAX_OK" }
lua verify_zach.lua
```

> Untuk detail arsitektur kode, line ranges, kontrak internal modul game asli, pantangan anti-cheat, dan template prompt handoff ke AI lain, baca [TECHNICAL_HANDOFF.md](./TECHNICAL_HANDOFF.md).
