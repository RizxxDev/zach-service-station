# TECHNICAL_HANDOFF.md — Zach's Service Station

Dokumen ini berisi seluruh konteks arsitektur, peta baris kode, kontrak internal 6 modul game asli, aturan anti-cheat/sintaks, serta prosedur pengujian otomatis agar pengembangan [zach_service_station.lua](./zach_service_station.lua) dapat langsung dilanjutkan di conversation atau AI lain tanpa kehilangan konteks.

---

## 1. Ringkasan Proyek & Status Terkini

- **File Target Utama**: `zach_service_station.lua` (**4,480 baris**, single-file Roblox Luau script yang tetap 100% valid di **Lua 5.4.8**, patuh limit 200 `local` per chunk via `ShopConfig`/`ShopState`/`ShopController` inside `do ... end`).
- **UI Framework**: Rayfield (`https://sirius.menu/rayfield`), 5 tab (`Checkout`, `Station Auto`, `Shop & Stock`, `Player & ESP`, `Settings & Debug`), `ConfigurationSaving` ke `ZachServiceStation/MainConfig`.
- **Unit Test Harness**: `verify_zach.lua` (**17 test end-to-end** dengan mock Roblox API + deterministic mock `os.clock` + static legacy symbol audit).
- **Status Fitur Aktif**:
  - **Auto Cashier Anti-Cancel**: Deteksi customer valid (`Register.Items` non-`Abandoned` + `CustomerId` valid & non-`Stealing` di `Workspace.Misc.Customers`), single-toggle (`AutoCashier`), auto-hit `MinigameRemote`, tracking `CheckoutVisual`, dan hanya keluar setelah event resmi `"Idle"` server + `Idle Exit Delay` (`0.5s–5s`, default `1.5s`).
  - **Auto Restock Rak + Auto Minigame (1 Toggle + Gamepass Detection)**: Menggunakan 1 toggle (`AutoRestockToggle`); membaca `Session.Bypass` dari `DeliveryAndHandling.Minigame.MinigameRemote` secara otomatis (`Bypass == true` = punya gamepass → auto-QTE mati; `Bypass == false` = tanpa gamepass → auto-hit multi-item konveyor di `Heartbeat` + patuh `InputRecovery`, serta otomatis `"Stop"` jika Urgent BloxBull, Toggle OFF, Pause `G`, atau `Delete GUI`).
  - **Urgent Auto Drink BloxBull (Priority 0)**: Saat `Stamina <= BloxBullMinStamina` & stok vendor tersedia & non-`TutorialMode`, langsung memutus sesi `Checkout` (`StopScanning`), `Crank` (`Stop`), maupun `Restock` (`Stop` termasuk lewat `Heartbeat` saat `PlaceAtShelf` menahan thread), langsung membuang `CarryingTrash` ke `Dumpster`, lalu minum `BuyBloxBull` mendahului semua tugas lain.
  - **Auto Claim Paycheck (Passive Background)**: Terintegrasi ke `ReplicatedStorage.TimePayout.Event` & `ReplicatedStorage.Paycheck.Event` (`ClaimType == "Playtime"`, skip `"Daily Wage"`, hormati `TimePayout_Eligible`, auto-`Sync` saat `Ready` tanpa token, dan backoff `5s` saat gagal) — berjalan pasif sebelum `isPlayerBusy` tanpa memotong Checkout/Crank.
  - **Budget-Aware Auto Buy Stock, Diskon, Bills Protection & Shift Profit Estimator (Tab 3 `Shop & Stock`)**: Berjalan pasif di background via `ReplicatedStorage.Remotes.ShopFunc:InvokeServer("SendOrder", { cart, quickDelivery, useWallet })` + `ReplicatedStorage.Assets.Products` + `StatHolder` (`pcall(require)` dengan 57-produk fallback `SHOP_FALLBACK_CATALOG`). Mendukung target isi secukupnya (`50%` Low Stock, `60%` Diskon, `Fuel` `100%`), alokasi 4 pos budget (`40/35/15/10%` dengan normalisasi dinamis, **Strict Cap** pos Diskon, & selective rollover non-diskon), tie-breaker **ROI Margin**, proteksi **Est. Bills** sepanjang hari (`120%` buffer + `Reserve Money`), deduplikasi `IncomingStock`, anti-markup (`Discount < 0`), fallback `Auto (Station -> Wallet)`, `TutorialMode` guard, dan kalkulator **Proyeksi Profit & Bills (1 Shift)** dengan auto-reset ganti hari (`Day`).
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
| **Pre-Busy Guard** | Transition & Busy | `isStationTransitioning`, `isPlayerBusy` | Memblokir tugas baru saat `CrankSessionId ~= nil`, `CheckoutSessionId ~= nil`, `RestockSessionId ~= nil`, `Anchored == true`, `ProximityPromptService.Enabled == false`, atau `LocalPlayer:GetAttribute("TaskLock")` ada di `BUSY_TASK_LOCKS`. |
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
| `L66–L206` | State, Lifecycle & Connection Tracker | Toggle flags (`AutoCashier`, `AutoRestock`, `AutoClaimPaycheck`, dll.), `ShopConfig`, `ShopState`, `ShopController`, `Crank*`, `Restock*`, `Checkout*`, `TimePayout*`/`Paycheck*` state, `Stats` (+ `Paycheck`, `Orders`), forward refs (`hasUrgentBloxBull`), `trackConnection` |
| `L207–L285` | Character & State Guards | `getCharacterParts`, `getCharacterRootPart`, `isStationTransitioning`, `isPlayerBusy` (+ `"Restocking"`), `isCarryingTrash`, `getCarryingBox`, `getWorkCFrame` |
| `L286–L515` | Prompt Cache & Classification | `isInsidePlayerCharacter`, `getPromptWorldPosition`, `getPromptAdornee`, `classifyPrompt`, `registerPrompt`, `unregisterPrompt`, `applyInstantPrompts`, `restoreAllPrompts`, `safeFirePrompt`, `getTaggedSafe` |
| `L485–L555` | UI & Movement Helpers | `getTotalActions`, `updateStatusUI`, `teleportIfAllowed`, `isWithinDistance` |
| `L556–L855` | FuelHandler Integration | `hasEnoughFuelForCar`, `findFinishFuelTarget`, `findRefuelTarget`, `findRepairPumpTarget`, `findCleaningKitPrompt`, `findWindshieldTarget`, `runPumpStep`, `runRepairPumpStep`, `runWindshieldStep` |
| `L856–L1118` | JanitorHandler Integration | `isToiletInUse`, `findDumpsterTarget`, `findTrashBinTarget`, `getDynamicMinDirt`, `isCleanPromptValid`, `getCleanWorkCFrame`, `findCleanTarget`, `runDisposeTrashStep`, `runJanitorStep` |
| `L1119–L1464` | DeliveryAndHandling & Minigame | `getBoxFunc`, `findBoxForProduct`, `findShelfSurfaceNeedingStock`, `onRestockMinigameEvent`, `ensureRestockMinigameRemoteBound`, `stopRestockSession`, `stepAutoRestockMinigame`, `runRestockStep` |
| `L1465–L1725` | CrankController Integration | `isValidCrankCycle`, `onCrankClientEvent`, `ensureCrankRemoteBound`, `stepAutoCrankMinigame`, `stopCrankSession`, `needsElectricityCrank`, `isCrankGeneratorPrompt`, `findCrankGeneratorTarget`, `runAutoStartCrankStep` |
| `L1726–L2139` | ProductHandler Integration | `getMainRemote`, `onCheckoutMinigameEvent`, `ensureCheckoutMinigameRemoteBound`, `stepAutoCheckoutMinigame`, `stopCheckoutSession`, `isValidWaitingItem`, `countPendingRegisterItems`, `isRealRegisterAvailable`, `findRealCheckoutTarget`, `findStealingCustomer`, `runStopThiefStep`, `needsBloxBull`, `findBloxBullVendor`, `hasUrgentBloxBull`, `runBloxBullStep` |
| `L2140–L2293` | Paycheck / TimePayout Integration | `enqueuePaycheckToken`, `removePendingPaycheckToken`, `onPaycheckReceiptEvent`, `onTimePayoutEvent`, `ensurePaycheckRemotesBound`, `stepAutoClaimPaycheck` |
| `L2294–L3160` | Auto Buy Stock, Budgeting & Shift Profit (`do..end`) | `SHOP_FALLBACK_CATALOG` (57 produk), `tryGetStatHolder`, `getStationSpendLimitSafe`, `computeFinancialSnapshot`, `syncShiftTracker`, `updateShiftProfitUI`, `buildShopOrderPlan` (2-Pass + Strict Discount Cap + Selective Rollover + ROI sort), `ShopController.stepAutoBuyStock` |
| `L3161–L3375` | ESP / Highlight Manager | `clearHighlights`, `refreshHighlights` (kandidat dari tag asli + `TrackedPrompts`, sort jarak, cap `<= 25`) |
| `L3376–L3641` | Checkout Entry & Main Loops | `runCheckoutStep`, `task.spawn` Scheduler Loop (pasif Paycheck + passive `ShopController.stepAutoBuyStock` + BloxBull preemption), `task.spawn` ESP Refresh Loop |
| `L3642–L3847` | Events, Debug Scanner & Cleanup | `CharacterAdded`, `LocalPlayer.Idled`, `runDebugPromptScan`, `fullCleanup` |
| `L3848–L4480` | Rayfield UI (5 Tabs) | `Tab 1 Checkout` (`L3864`), `Tab 2 Station Auto` (`L3915`), `Tab 3 Shop & Stock` (`L4031`, `do..end`), `Tab 4 Player & ESP` (`L4277`), `Tab 5 Settings & Debug` (`L4412`), `LoadConfiguration` (`L4478`) |

---

## 4. Kontrak Internal 6 Modul Asli Game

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
- **Taruh ke Rak (Stage 2) & Conveyor Minigame**:
  - `ReplicatedStorage.Remotes.BoxFunc:InvokeServer("PlaceAtShelf", { shelf, validPart })` **menahan (yield)** coroutine pemanggil hingga minigame selesai (saat `Bypass == false`).
  - Remote minigame: `ReplicatedStorage.DeliveryAndHandling.Minigame.MinigameRemote` (`OnClientEvent`: `"Session"` berisi `{ Id, Bypass, ItemName, CanOfferAvoidMinigames }`, multi-item `"Cycle"` paralel dengan `Sequence`/`HitStart`/`HitEnd`/`TargetTime`/`Deadline`, `"InputRecovery"` dengan `EndTime`, `"Result"`, `"Recovery"`, dan `"End"`).
  - Client `FireServer`: `"Attempt", sessionId, sequence, serverTime` (tepat di `[TargetTime/center, HitEnd]` dan `serverTime >= InputRecovery.EndTime`) serta `"Stop", sessionId`. Note: Preemption Urgent BloxBull untuk minigame restock WAJIB dicek di `RunService.Heartbeat` karena scheduler utama tertahan oleh `BoxFunc:InvokeServer`.

### E. `CrankController`
- **Remote**: `ReplicatedStorage.Remotes.CrankGenerator` (`Protocol = 4`).
- **`OnClientEvent` Actions**: `"Open"` (`Id`, `Protocol=4`), `"Started"`/`"Cycle"` (`Cycle`, `CycleStart`, `Duration`, `TargetAngle`, `Config.SkillWindowDegrees`, `Resynced`), `"Feedback"` (`NextCycle`), `"Stopped"` (`Reason = "NoEnergy" | "BatteryFull" | ...`).
- **`FireServer` Client → Server**:
  - Tap minigame: `CrankRemote:FireServer("Tap", CrankSessionId, pkt.Cycle, Workspace:GetServerTimeNow())` (dipicu saat `diff <= halfWindow * 0.45` atau melewati target dalam `halfWindow * 0.9`).
  - Keluar darurat (dipakai Urgent BloxBull): `CrankRemote:FireServer("Stop", CrankSessionId)`.
- **Listrik & Generator**: `Workspace.Dynamic.FuelTanks` (`Electricity`, `Electricity_Max`); cek `Stamina >= CrankMinStamina` (`25`); model bernama mengandung `"FuelStorage_Cranker"` dengan preferensi `"FuelStorage_Cranker_Upgraded"`.

### F. `Paycheck` & `TimePayout`
- **Remotes**:
  - `ReplicatedStorage.TimePayout.Event` (`RemoteEvent`): client mengirim `"Sync"` atau `"Claim", token`; server membalas `"ClaimResult", { Token, Ok, Error }`.
  - `ReplicatedStorage.Paycheck.Event` (`RemoteEvent`): server mengirim receipt `{ Id, ClaimType, Amount, Reason, Author, ... }`. Hanya `ClaimType == "Playtime"` dengan `Id` string valid yang diklaim via `TimePayout` (`Reason == "Daily Wage"` diabaikan oleh script karena `Paycheck` server juga menolak / non-playtime receipt cukup diselesaikan di UI).
- **`LocalPlayer` Attributes**: `TimePayout_Ready` (`boolean`), `TimePayout_Token` (`string`), `TimePayout_Eligible` (`boolean`, bila `false` perlu join group Roblox), `TimePayout_Amount`, `TimePayout_Rate`, `TimePayout_NextAt`.
- **Aturan Client**: Gunakan claim timeout `10s`, cooldown antar claim sukses `0.35s`, `Sync` throttle `2.5s` (saat `Ready` tetapi token kosong), dan backoff `5s` saat `ClaimResult` `Ok == false`.

### G. `ShopZone` & `StatHolder` (Auto Buy Stock, Budgeting & Shift Profit)
- **Remote**: `ReplicatedStorage.Remotes.ShopFunc:InvokeServer("SendOrder", { cartTable, quickDeliveryBool, useWalletBoolOrNil })` (`cartTable` berisi `[productName] = integerQty`; argumen ke-3 `true` = `Wallet`, `nil` = `Station`).
- **Produk Gudang (`ReplicatedStorage.Assets.Products`)**: tiap child punya attributes `Unlocked` (`boolean`), `Category` (`"General" | "Fuel" | "Garage"`), `StorageCapacity`, `StoredQuantity`, `IncomingStock` (stok sedang dikirim — wajib dikurangkan agar anti double-order), `Discount` (`> 0` diskon, `< 0` markup), `Sale`. `Electricity` bertanda `Hidden = true` wajib di-skip.
- **Kas & Izin Station (`StatHolder`)**: `Workspace.Dynamic.Station` (`Money`, `EstBills`), `LocalPlayer` (`Money`, `Contributions`, `Permission_PuchaseStock` [typo asli game], `Permission_CommissionBypass`, `Permission_ManagerAuthority`), `Workspace` (`Day`, `GameClockTime`, `Gamemode`, `TutorialMode`). Catatan kompatibilitas Lua 5.4: gunakan helper `clampNumber` (hindari `math.clamp`) dan batasi jumlah `local` level top-chunk di bawah `200` dengan membungkus sub-modul internal dalam blok `do ... end`.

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
- **17 Suite Unit Test (`TEST 1` – `TEST 17`)**:
  - `TEST 1–3`: UI tabs (`5` tabs) & config, Wait-for-Customer guard (kosong/`Abandoned`/orphan `CustomerId`/`Stealing`), single-toggle Teleport + `StartScanning` + Minigame `Attempt`.
  - `TEST 4–5`: Anti-cancel mid-scan (`CheckoutVisual` `Preparing`/`Pickup`/`Scan`, `Bypass`, gap `Result → Idle` dengan `Register.Items = 0` sementara `AutoPump` + `StopThief` + `Checkout_2` aktif), full `1.5s` delay + pembatalan countdown bila item baru masuk.
  - `TEST 6–7`: Safe exit Toggle OFF / Pause `G`, proteksi sesi manual, dan `AutoTeleport = false` terhadap jarak kasir.
  - `TEST 8–13`: Instant ProximityPrompt + restore, Guards (`TaskLock`/`Anchored`/`ProximityPromptService`), FuelHandler, JanitorHandler + Delivery 2-Step Restock, CrankGenerator (`Protocol = 4`) + `AutoStopThief` + `AutoBuyBloxBull`, ESP `<= 25` Highlight, Keybinds `F`/`G`, Anti-AFK, Debug Scanner, Full Cleanup (`#spawned == 0`, semua signal `0`).
  - `TEST 14`: Urgent BloxBull Preemption — memutus Checkout di tengah `"Scan"`, memutus Crank aktif, menghormati stok vendor `0`, serta membuang 1 kantong sampah langsung ke `Dumpster` sebelum minum `BuyBloxBull`.
  - `TEST 15`: Auto Claim Paycheck — guard `TimePayout_Eligible == false`, auto-`Sync` saat `Ready` tanpa token, passive `Claim` saat Checkout aktif tanpa memutus Checkout, stacked Playtime receipts (abaikan `"Daily Wage"` & non-Playtime), backoff `5s` saat `ClaimResult` gagal, serta disconnect semua remote saat `Delete GUI`.
  - `TEST 16`: Auto Restock Minigame — 1 toggle (`AutoRestockToggle`), `Bypass == true` (punya gamepass) tidak mengirim `Attempt`, `Bypass == false` menembak multi-item konveyor tepat di window sambil patuh `InputRecovery`, Urgent BloxBull memicu `"Stop"` lewat `Heartbeat`, proteksi sesi manual saat toggle OFF, dan disconnect bersih pada `Delete GUI`.
  - `TEST 17`: Budget-Aware Auto Buy Stock, Diskon, Bills & Shift Profit (`17a` target `50%` General vs `100%` Fuel + `IncomingStock` dedup + filter Hidden/Locked/Garage; `17b` Diskon `60%` + Strict Discount Budget Cap tanpa rollover ke Diskon; `17c` selective rollover pos non-diskon; `17d` proteksi `EstBills` buffer `120%` sepanjang hari + `Reserve Money`; `17e` prioritas ROI tertinggi saat budget ketat; `17f` anti-markup `Discount < 0` + fallback `Auto -> Wallet` + `TutorialMode` guard; `17g` panel Proyeksi Profit & Bills + auto-reset ganti hari `Day`).

---

## 7. Template Prompt Handoff untuk Conversation / AI Baru

Salin prompt di bawah ini saat memulai sesi atau conversation baru dengan AI:

```text
Saya sedang melanjutkan pengembangan script Roblox `zach_service_station.lua` di `d:\script\`.
Sebelum membaca atau mengedit kode apa pun:
1. Baca `d:\script\TECHNICAL_HANDOFF.md` secara menyeluruh untuk memahami arsitektur, peta baris kode, kontrak 6 modul internal game asli, pantangan anti-cheat/sintaks Lua 5.4+Luau, serta aturan git staging.
2. Setelah melakukan perubahan pada `d:\script\zach_service_station.lua`, wajib jalankan:
   `luac -p zach_service_station.lua` (harus SYNTAX_OK) dan `lua verify_zach.lua` (harus ALL_TESTS_PASSED, dan tambah/update test baru jika ada perilaku baru).

Tugas lanjutan saya saat ini adalah:
<TULIS FITUR / PERBAIKAN YANG DIINGINKAN DI SINI>
```
