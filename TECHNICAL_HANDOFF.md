# TECHNICAL_HANDOFF.md — Zach's Service Station

Dokumen ini berisi seluruh konteks arsitektur, peta baris kode, kontrak internal 5 modul game asli, aturan anti-cheat/sintaks, serta prosedur pengujian otomatis agar pengembangan [zach_service_station.lua](./zach_service_station.lua) dapat langsung dilanjutkan di conversation atau AI lain tanpa kehilangan konteks.

---

## 1. Ringkasan Proyek & Status Terkini

- **File Target Utama**: `zach_service_station.lua` (**2,907 baris**, single-file Roblox Luau script yang tetap 100% valid di **Lua 5.4.8**).
- **UI Framework**: Rayfield (`https://sirius.menu/rayfield`), 4 tab, `ConfigurationSaving` ke `ZachServiceStation/MainConfig`.
- **Unit Test Harness**: `verify_zach.lua` (**14 test end-to-end** dengan mock Roblox API + deterministic mock `os.clock` + static legacy symbol audit).
- **Status Fitur Aktif**:
  - **Auto Cashier Anti-Cancel**: Deteksi customer valid (`Register.Items` non-`Abandoned` + `CustomerId` valid & non-`Stealing` di `Workspace.Misc.Customers`), single-toggle (`AutoCashier`), auto-hit `MinigameRemote`, tracking `CheckoutVisual`, dan hanya keluar setelah event resmi `"Idle"` server + `Idle Exit Delay` (`0.5s–5s`, default `1.5s`).
  - **Urgent Auto Drink BloxBull (Priority 0)**: Saat `Stamina <= BloxBullMinStamina` & stok vendor tersedia & non-`TutorialMode`, langsung memutus sesi `Checkout` (`StopScanning`) dan `Crank` (`Stop`), langsung membuang `CarryingTrash` ke `Dumpster`, lalu minum `BuyBloxBull` mendahului semua tugas lain.
  - **FuelHandler**, **JanitorHandler**, **DeliveryAndHandling (2-Tahap)**, **CrankController (`Protocol = 4`)**, **AutoStopThief**, **ESP Highlight (maks. 25)**, **Instant ProximityPrompt**, **Anti-AFK**, **Debug Prompt Scanner**, dan **Full Cleanup**.
- **Sistem Legacy yang Sudah Dihapus Permanen** *(JANGAN dihidupkan kembali)*:
  - Legacy `Workspace:FindFirstChild("Checkouts")` item-by-item prompt scanner (`getRegisterClosestTo`, `getItemsFromRegister`, `getEnabledPromptsInItem`, `hasEnabledPromptsInItems`, `findRegisterWithItems`, `isPromptWithinRange`, `executeCheckoutItems`, `isDescendantOfCheckouts`).
  - Sistem Ping-Pong koordinat manual & persistensi JSON (`DEFAULT_POS_KASIR1`, `DEFAULT_POS_KASIR2`, `POSITIONS_FILE`, `positions.json`, `PosKasir1`, `PosKasir2`, `CurrentKasir`, `formatCFrame`, `savePositions`, `decodeCFrameTable`, `loadPositions`, `updateKasirPosUI`, `KasirPosParagraph`, `HttpService`).
  - Kontrol UI & standby teleport lama (`ScanAllRegistersToggle`, `DelaySlider`/`ScanDelay`, `AutoCheckoutMinigameToggle`, standby kasir teleport fallback, dan `hasPendingStationWork`).

---

## 2. Arsitektur & Alur Eksekusi

### Flowchart Loop Scheduler Utama & Anti-Cancel / Preemption

```mermaid
flowchart TD
    Tick["Scheduler Loop Tick"] --> Paused{"AutoFarmPaused ATAU Transitioning ATAU Sit?"}
    Paused -- "Ya" --> WaitPause["Jika Paused & CheckoutAutoManaged -> stopCheckoutSession; task.wait"]
    Paused -- "Tidak" --> UrgentCheck{"hasUrgentBloxBull? (Stamina <= Min & Vendors > 0)"}

    UrgentCheck -- "Ya" --> Preempt["Jika CheckoutSessionId -> stopCheckoutSession; Jika CrankSessionId -> stopCrankSession"]
    Preempt --> BusyUrgent{"isPlayerBusy?"}
    BusyUrgent -- "Ya" --> WaitBusy["Tunggu Server End/Stopped"]
    BusyUrgent -- "Tidak" --> TrashUrgent{"isCarryingTrash?"}
    TrashUrgent -- "Ya" --> DumpUrgent["Teleport & Fire ThrowTrashbag (Dumpster)"]
    TrashUrgent -- "Tidak" --> DrinkUrgent["Teleport & Fire BuyBloxBull"]

    UrgentCheck -- "Tidak" --> ActiveCO{"CheckoutSessionId ~= nil?"}
    ActiveCO -- "Ya" --> COAutoCheck{"AutoCashier == false?"}
    COAutoCheck -- "Ya (AutoManaged)" --> StopCO["stopCheckoutSession"]
    COAutoCheck -- "Tidak" --> COBusy{"Broken/PowerMati -> Stop; Ada Item/Cycle/Visual -> Reset Idle; Else CheckoutIdle >= Delay -> stopCheckoutSession"}
    ActiveCO -- "Tidak" --> BusyNormal{"isPlayerBusy?"}
    COBusy --> BusyNormal

    BusyNormal -- "Ya" --> WaitBusy
    BusyNormal -- "Tidak" --> Priorities["Priority 0.25 Trash -> 0.5 Thief -> 1 Checkout -> 2 Fuel -> 3 Clean -> 4 Restock -> 5 Crank"]
    Priorities --> Standby["Jika didWork == false -> Update Idle/Standby (Tanpa Teleport Paksa)"]
```

### Tabel Urutan Prioritas & Guards

| Urutan | Modul / Sistem | Fungsi Eksekutor | Kondisi Pemicu Utama |
|---|---|---|---|
| **Pre-Busy Guard** | Transition & Busy | `isStationTransitioning`, `isPlayerBusy` | Memblokir tugas baru saat `CrankSessionId ~= nil`, `CheckoutSessionId ~= nil`, `Anchored == true`, `ProximityPromptService.Enabled == false`, atau `LocalPlayer:GetAttribute("TaskLock")` ada di `BUSY_TASK_LOCKS`. |
| **Priority 0 (Urgent)** | `ProductHandler` (BloxBull) | `hasUrgentBloxBull`, `runBloxBullStep` | `AutoBuyBloxBull`, bukan `TutorialMode`, cooldown habis, `Stamina <= BloxBullMinStamina`, `Vendors.Available > 0`, vendor tidak `InUse`. |
| **Priority 0.25** | `JanitorHandler` (Hand-Free) | `runDisposeTrashStep` | `AutoClean` dan `CarryingTrash == true` serta (`CarryingTrash_Amount >= 2` atau tidak ada `TrashBin` siap). |
| **Priority 0.5** | `ProductHandler` (Thief) | `runStopThiefStep` | `AutoStopThief` dan NPC di `Workspace.Misc.Customers` punya `Stealing == true`. |
| **Priority 1** | `ProductHandler` (Checkout) | `runCheckoutStep` | `AutoCashier`, bukan `CarryingTrash`, cooldown habis, ada register bertag `"Checkout"` ready dengan `countPendingRegisterItems > 0`. |
| **Priority 2** | `FuelHandler` | `runPumpStep`, `runRepairPumpStep`, `runWindshieldStep` | `FinishFuel` (`AwaitingFuelFinish`) → `Refuel` → `RepairPump` (`Broken`) → `CleaningKit` + `CleanWindshield`. |
| **Priority 3** | `JanitorHandler` | `runJanitorStep` | `Clean` valid (termasuk guard `Toilet.InUse` & transparansi) → `EmptyTrashbin` (`State >= 0.2`). |
| **Priority 4** | `DeliveryAndHandling` | `runRestockStep` | Pegang `RestockBox` → `BoxFunc:InvokeServer("PlaceAtShelf", { shelf, validPart })`; else ambil `StorageBox`/`DeliveryBox` via `PickUp`. |
| **Priority 5** | `CrankController` | `runAutoStartCrankStep` | `AutoStartCrank`, `CrankSessionId == nil`, `Electricity / Electricity_Max < CrankStartThreshold`, `Stamina >= CrankMinStamina`. |

`BUSY_TASK_LOCKS`: `RefuelingCar`, `RepairingPump`, `WashingWindshield`, `Cleaning`, `ThrowTrashbag`, `PlacingProducts`, `ScanningItems`, `DrinkingBloxBull`.

---

## 3. Peta Kode & Line Ranges (`zach_service_station.lua`)

| Baris | Seksi / Komponen | Simbol Kunci |
|---|---|---|
| `L1–L18` | Header & Services | `Players`, `Workspace`, `VirtualUser`, `CollectionService`, `ReplicatedStorage`, `ProximityPromptService`, `RunService`, `LocalPlayer` |
| `L19–L65` | Constants & Config | `CONFIG_FOLDER`, `MAX_HIGHLIGHTS`, `ESP_COLORS`, `BUSY_TASK_LOCKS`, `EXACT_PROMPT_CATEGORY`, `STATION_CATEGORY_ORDER`, `STATION_KEYWORDS` |
| `L66–L157` | State, Lifecycle & Connection Tracker | Toggle flags, `Crank*` state, `Checkout*` state (`CheckoutIsIdle`, `CheckoutVisualMode`, `CheckoutIdleSince`, `CheckoutAutoManaged`), `Stats`, `trackConnection` |
| `L158–L235` | Character & State Guards | `getCharacterParts`, `getCharacterRootPart`, `isStationTransitioning`, `isPlayerBusy`, `isCarryingTrash`, `getCarryingBox`, `getWorkCFrame` |
| `L236–L440` | Prompt Cache & Classification | `isInsidePlayerCharacter`, `getPromptWorldPosition`, `getPromptAdornee`, `classifyPrompt`, `registerPrompt`, `unregisterPrompt`, `applyInstantPrompts`, `restoreAllPrompts`, `safeFirePrompt`, `getTaggedSafe` |
| `L441–L501` | UI & Movement Helpers | `getTotalActions`, `updateStatusUI`, `teleportIfAllowed`, `isWithinDistance` |
| `L502–L799` | FuelHandler Integration | `hasEnoughFuelForCar`, `findFinishFuelTarget`, `findRefuelTarget`, `findRepairPumpTarget`, `findCleaningKitPrompt`, `findWindshieldTarget`, `runPumpStep`, `runRepairPumpStep`, `runWindshieldStep` |
| `L800–L1063` | JanitorHandler Integration | `isToiletInUse`, `findDumpsterTarget`, `findTrashBinTarget`, `getDynamicMinDirt`, `isCleanPromptValid`, `getCleanWorkCFrame`, `findCleanTarget`, `runDisposeTrashStep`, `runJanitorStep` |
| `L1064–L1226` | DeliveryAndHandling Integration | `getBoxFunc`, `findBoxForProduct`, `findShelfSurfaceNeedingStock`, `runRestockStep` |
| `L1227–L1487` | CrankController Integration | `isValidCrankCycle`, `onCrankClientEvent`, `ensureCrankRemoteBound`, `stepAutoCrankMinigame`, `stopCrankSession`, `needsElectricityCrank`, `isCrankGeneratorPrompt`, `findCrankGeneratorTarget`, `runAutoStartCrankStep` |
| `L1488–L1901` | ProductHandler Integration | `getMainRemote`, `onCheckoutMinigameEvent`, `ensureCheckoutMinigameRemoteBound`, `stepAutoCheckoutMinigame`, `stopCheckoutSession`, `isValidWaitingItem`, `countPendingRegisterItems`, `isRealRegisterAvailable`, `findRealCheckoutTarget`, `findStealingCustomer`, `runStopThiefStep`, `needsBloxBull`, `findBloxBullVendor`, `hasUrgentBloxBull`, `runBloxBullStep` |
| `L1902–L2116` | ESP / Highlight Manager | `clearHighlights`, `refreshHighlights` (kandidat dari tag asli + `TrackedPrompts`, sort jarak, cap `<= 25`) |
| `L2117–L2342` | Checkout Entry & Main Loops | `runCheckoutStep`, `task.spawn` Scheduler Loop (`L2164–L2332`), `task.spawn` ESP Refresh Loop (`L2334–L2341`, interval `0.5s`) |
| `L2343–L2540` | Events, Debug Scanner & Cleanup | `CharacterAdded`, `LocalPlayer.Idled`, `runDebugPromptScan`, `fullCleanup` |
| `L2541–L2907` | Rayfield UI (4 Tabs) | `Tab 1 Checkout` (`L2556`), `Tab 2 Station Auto` (`L2605`), `Tab 3 Player & ESP` (`L2716`), `Tab 4 Settings & Debug` (`L2842`), `LoadConfiguration` (`L2906`) |

---

## 4. Kontrak Internal 5 Modul Asli Game

*(Source code server/client game aslinya tidak disimpan di repository ini; rangkuman di bawah berasal dari hasil dekompilasi modul asli game yang diverifikasi di sesi pengembangan.)*

### A. `ProductHandler` (`ReplicatedStorage.ProductHandler.Minigame.MinigameRemote` + `ReplicatedStorage.Remote`)
- **Register Kasir**: Model dengan CollectionService tag `"Checkout"`, nama `^Checkout_`.
  - Attributes: `Broken` (`boolean`), `PowerPowered` (`boolean`), `PowerEnabled` (`boolean`), `InUse` (`boolean`).
  - Children: `Root.WorkPosition` (`Attachment`), `Root.Prompt.StartScanning` (`ProximityPrompt`), `Items` (`Folder`).
- **Item di Meja (`Register.Items`)**:
  - Attribute `Abandoned == true` jika item gagal/ditinggalkan.
  - Attribute `CustomerId`: menunjuk ke child `Workspace.Misc.Customers:FindFirstChild(tostring(CustomerId))`.
  - **Fakta Kritis Server**: Saat server mulai men-scan sebuah item, server memindahkan instance item tersebut dari `Register.Items` ke `Workspace.Misc.Debris` dan meng-anchor `Item.Root`. Akibatnya `#Register.Items:GetChildren()` langsung turun menjadi `0` **sebelum** item selesai di-scan & dibayar!
- **Minigame & Session Events (`MinigameRemote.OnClientEvent`)**:
  - `"Session"`: `{ Id, Register, Bypass }` → sesi aktif dimulai.
  - `"CheckoutVisual"`: `{ Id, Mode, ... }` → mode visual seperti `"Preparing"`, `"Pickup"`, `"Scan"`, `"Idle"`. Note: dalam mode `Bypass = true`, `"Cycle"` tidak pernah dikirim, hanya visual/payout.
  - `"Cycle"`: `{ Id, Sequence, HitStart, HitEnd, ... }` → client membalas `MinigameRemote:FireServer("Attempt", CheckoutSessionId, cycle.Sequence, Workspace:GetServerTimeNow())` di dalam `[center, HitEnd]`.
  - `"Result"`: `{ Id, Sequence, Hit }` → item selesai dievaluasi (`Stats.Checkout + 1` jika `Hit == true`). Server lalu masih menjalankan payout (`rewardSuccessfulScan`) sebelum lanjut atau idle.
  - `"Idle"`: `{ Id }` → sinyal otoritatif dari server bahwa semua item valid selesai dan `Register.Items` benar-benar kosong.
  - `"CancelCycle"`: `{ Id }` → cycle dibatalkan.
  - `"End"`: `{ Id }` → sesi kasir berakhir dan player dilepas server.
- **Berhenti Kasir**: `ReplicatedStorage.Remote:FireServer("StopScanning", CheckoutSessionId)`.
- **Pencuri**: `Workspace.Misc.Customers` model dengan attribute `Stealing == true`; prompt `StopThief` atau `Remote:FireServer("StopThief", thiefModel)`.
- **BloxBull**: Prompt `BuyBloxBull` di vendor model (`InUse ~= true`). Validasi server `ProductHandler` mewajibkan: `Workspace:GetAttribute("TutorialMode") ~= true`, `Workspace.Dynamic.Vendors:GetAttribute("Available") > 0`, karakter tidak membawa `CarryingTrash`, `TaskLock == nil` (`BoxTaskHandoff` dapat mengembalikan box, namun tidak bisa `TaskLock` lain).

### B. `FuelHandler`
- **Tag `"RefuelingCar"`**:
  - Attributes: `AwaitingFuelFinish`, `IsRefilling`, `IsRefueld`, `RefuelDeparting`, `RequiredFuel`, `EventIncidentId` (`"GhostCar"` melewati cek pompa/tangki tertentu), `IsWindshieldWashing`, `WindshieldWashed`.
  - Children: `Lid.FinishFuel` (prioritas lebih tinggi dari `Lid.Refuel`!), `Lid.Refuel`, `Root.Pump` (`ObjectValue` menunjuk ke `FuelPump`), `Root.WashWindow.CleanWindshield`, `Root.WashWindow_Pos`.
- **Tag `"FuelPump"`**:
  - Attributes: `Type` (e.g. `"Gasoline87"` atau `"Electricity"`), `Broken`, `PowerEnabled`, `PowerPowered`.
  - Children: `Root.WorkPosition`, `ProximityPoint.RepairPump`.
- **Tangki BBM**: `Workspace.Dynamic.FuelTanks:GetAttribute(pumpType)` dibandingkan dengan `car:GetAttribute("RequiredFuel")`.
- **Kit Kaca**: `LocalPlayer.Character:GetAttribute("GotWindshieldCleaningKit") == true`; jika belum punya, cari prompt bernama `"CleaningKit"`.

### C. `JanitorHandler`
- **Tag `"TrashBin"`**: `State >= 0.2`, `not IsEmptying`, `Root.EmptyTrashbin`, `Root.WorkPosition`.
- **Tag `"Dumpster"`**: `not InUse`, `ThrowTrashbag`, `WorkPosition`.
- **State Sampah Player**: `character:GetAttribute("CarryingTrash") == true` dan `CarryingTrash_Amount` (kapasitas normal hingga `2`; namun Urgent BloxBull langsung buang ke `Dumpster` meskipun baru bawa `1`).
- **Prompt `"Clean"`** (wajib lulus `isCleanPromptValid`):
  - `ObjectText == "Mud Pile" | "Puddle" | "Dirt Stain"`: `prompt.Parent:GetAttribute("InProgress") ~= true`.
  - `ObjectText == "Dirty Window"`: cek `Workspace.Dynamic.Station.Windows:GetAttribute("MinDirtToClean")` dan `Sand.Transparency < (1 - minDirt)`.
  - `ObjectText == "Clean Solar Panel"`: cek `Workspace.Dynamic.SolarPanels:GetAttribute("MinDirtToClean")`, `Panel.Transparency == 0`, dan `Dirt.Transparency < (1 - minDirt)`.
  - `ObjectText == "Customer Toilet" | "Customer Sink" | "Customer Mirror"`: `Workspace.Dynamic.Station.Toilet:GetAttribute("InUse") ~= true` dan `Dirt.Transparency < 0.9`.

### D. `DeliveryAndHandling`
- **Tag `"Shelf"`** (fallback `Workspace.Dynamic.Shelves`):
  - Skip jika `Category == "Garage"` atau (`TutorialMode == true` dan `TutorialTaskComplete == true`).
  - Children `BasePart` bernama `^Valid_`: attributes `CurrentProduct` (string non-kosong), `Amount < Max`.
- **Tag `"StorageBox"` & `"DeliveryBox"`**:
  - `DisplayOnly ~= true`, `Content == productName`, `Amount > 0`, `box.Parent:GetAttribute("Locked") ~= true`.
  - Prompt `ProximityPos.PickUp`.
- **Box Di Tangan**: `character:FindFirstChild("RestockBox")` dengan attribute `Content` dan `Amount`.
- **Taruh ke Rak (Stage 2)**: `ReplicatedStorage.Remotes.BoxFunc:InvokeServer("PlaceAtShelf", { shelf, validPart })`.

### E. `CrankController`
- **Remote**: `ReplicatedStorage.Remotes.CrankGenerator` (`Protocol = 4`).
- **`OnClientEvent` Actions**: `"Open"` (`Id`, `Protocol=4`), `"Started"`/`"Cycle"` (`Cycle`, `CycleStart`, `Duration`, `TargetAngle`, `Config.SkillWindowDegrees`, `Resynced`), `"Feedback"` (`NextCycle`), `"Stopped"` (`Reason = "NoEnergy" | "BatteryFull" | ...`).
- **`FireServer` Client → Server**:
  - Tap minigame: `CrankRemote:FireServer("Tap", CrankSessionId, pkt.Cycle, Workspace:GetServerTimeNow())` (dipicu saat `diff <= halfWindow * 0.45` atau melewati target dalam `halfWindow * 0.9`).
  - Keluar darurat (dipakai Urgent BloxBull): `CrankRemote:FireServer("Stop", CrankSessionId)`.
- **Listrik & Generator**: `Workspace.Dynamic.FuelTanks` (`Electricity`, `Electricity_Max`); cek `Stamina >= CrankMinStamina` (`25`); model bernama mengandung `"FuelStorage_Cranker"` dengan preferensi `"FuelStorage_Cranker_Upgraded"`.

---

## 5. Aturan Keras, Anti-Cheat & Pitfalls

1. **Honeypot Ban (`PromptPurchase`)**: Jangan pernah memanggil atau mengotomatisasi `Remote:FireServer("PromptPurchase", ...)`. Server *Zach's Service Station* menggunakannya sebagai perangkap anti-cheat.
2. **Server `ExploitFlags` pada `Clean` Prompts**: Jangan pernah memicu prompt `Clean` yang `Enabled == false`, di bawah `MinDirtToClean`, saat `InProgress == true`, atau saat `Toilet.InUse == true`.
3. **Kompatibilitas Mutlak Lua 5.4 + Luau**: Script WAJIB lolos `luac -p` (Lua 5.4.8) sekaligus jalan di Roblox Luau.
   - **DILARANG** memakai sintaks khusus Luau: `+=`, `-=`, `*=`, `continue`, type annotation (`x: number`), atau ekspresi `if ... then ... else ...`.
4. **Safe Child Lookups**: Jangan tulis `if obj:FindFirstChild("Root") and obj.Root.WorkPosition`. Simpan referensi (`local root = obj and obj:FindFirstChild("Root"); local wp = root and root:FindFirstChild("WorkPosition")`) agar aman di game maupun mock Lua.
5. **Anti-Cancel Checkout Invariant**: Jangan pernah menghentikan `CheckoutSessionId` hanya karena `countPendingRegisterItems(CheckoutActiveRegister) == 0` — tunggu event resmi `"Idle"` dari server dan jalankan full `CheckoutIdleExitDelay` (kecuali kasir rusak/mati listrik, Urgent BloxBull, AutoCashier OFF, Pause `G`, atau `Delete GUI`).
6. **Manual Session Protection**: Sesi kasir yang dibuka manual oleh user saat `AutoCashier == false` (`CheckoutAutoManaged == false`) **tidak boleh** di-auto-hit maupun di-auto-exit oleh scheduler (kecuali kondisi darurat Urgent BloxBull jika user menyalakan `AutoBuyBloxBull`).
7. **Memory & Connection Hygiene**: Semua `RBXScriptConnection` wajib dibungkus `trackConnection(...)` agar `fullCleanup()` memutus semuanya (target di test: `CountConnected() == 0` & `#spawned == 0`).
8. **Lingkungan Windows PowerShell 5.1 & GitHub Push**:
   - Di PowerShell 5.1, gunakan `;` dan cek `$LASTEXITCODE` (jangan gunakan `&&` atau `||`).
   - Workspace `d:\script` juga berisi file lain (`demonology.txt`, `solsrng.lua`, `test.lua`, `Script Game Roblox/`) yang **tidak** boleh masuk Git. Jangan jalankan `git init` di `d:\script`; push melalui folder staging terpisah menggunakan `git -c http.sslBackend=openssl` (karena Windows Schannel di mesin ini gagal root CA `SEC_E_UNTRUSTED_ROOT`, sementara `http.sslBackend=openssl` memverifikasi TLS dengan aman **tanpa** `sslVerify=false`).

---

## 6. Alur Testing & Verifikasi

Setiap perubahan pada `zach_service_station.lua` wajib lulus dua pemeriksaan ini sebelum dianggap selesai:

```powershell
luac -p zach_service_station.lua; if ($LASTEXITCODE -eq 0) { Write-Output "SYNTAX_OK" }
lua verify_zach.lua
```

`verify_zach.lua` menggunakan:
- **Static Legacy Audit**: Memastikan simbol-simbol legacy (`PosKasir1`, `PosKasir2`, `positions.json`, `ScanAllRegisters`, `ScanDelay`, `getRegisterClosestTo`, `executeCheckoutItems`, `AutoCheckoutMinigameToggle`, `hasPendingStationWork`, `HttpService`, dll.) tidak muncul kembali.
- **Deterministic Mock `os.clock`**: Memungkinkan pengujian delay/cooldown/debounce (`Idle Exit Delay` 1.5s, `CheckoutStartCooldown` 1s, `BloxBullCooldown` 8s, `0.6s` stop debounce) secara instan tanpa `sleep`.
- **14 Suite Unit Test (`TEST 1` – `TEST 14`)**:
  - `TEST 1–3`: UI tabs & config, Wait-for-Customer guard (kosong/`Abandoned`/orphan `CustomerId`/`Stealing`), single-toggle Teleport + `StartScanning` + Minigame `Attempt`.
  - `TEST 4–5`: Anti-cancel mid-scan (`CheckoutVisual` `Preparing`/`Pickup`/`Scan`, `Bypass`, gap `Result → Idle` dengan `Register.Items = 0` sementara `AutoPump` + `StopThief` + `Checkout_2` aktif), full `1.5s` delay + pembatalan countdown bila item baru masuk.
  - `TEST 6–7`: Safe exit Toggle OFF / Pause `G`, proteksi sesi manual, dan `AutoTeleport = false` terhadap jarak kasir.
  - `TEST 8–13`: Instant ProximityPrompt + restore, Guards (`TaskLock`/`Anchored`/`ProximityPromptService`), FuelHandler, JanitorHandler + Delivery 2-Step Restock, CrankGenerator (`Protocol = 4`) + `AutoStopThief` + `AutoBuyBloxBull`, ESP `<= 25` Highlight, Keybinds `F`/`G`, Anti-AFK, Debug Scanner, Full Cleanup (`#spawned == 0`, semua signal `0`).
  - `TEST 14`: Urgent BloxBull Preemption — memutus Checkout di tengah `"Scan"`, memutus Crank aktif, menghormati stok vendor `0`, serta membuang 1 kantong sampah langsung ke `Dumpster` sebelum minum `BuyBloxBull`.

---

## 7. Template Prompt Handoff untuk Conversation / AI Baru

Salin prompt di bawah ini saat memulai sesi atau conversation baru dengan AI:

```text
Saya sedang melanjutkan pengembangan script Roblox `zach_service_station.lua` di `d:\script\`.
Sebelum membaca atau mengedit kode apa pun:
1. Baca `d:\script\TECHNICAL_HANDOFF.md` secara menyeluruh untuk memahami arsitektur, peta baris kode, kontrak 5 modul internal game asli, pantangan anti-cheat/sintaks Lua 5.4+Luau, serta aturan git staging.
2. Setelah melakukan perubahan pada `d:\script\zach_service_station.lua`, wajib jalankan:
   `luac -p zach_service_station.lua` (harus SYNTAX_OK) dan `lua verify_zach.lua` (harus ALL_TESTS_PASSED, dan tambah/update test baru jika ada perilaku baru).

Tugas lanjutan saya saat ini adalah:
<TULIS FITUR / PERBAIKAN YANG DIINGINKAN DI SINI>
```
