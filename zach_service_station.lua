-- Zach's Service Station | Auto Farm, QoL & Utility
-- Integrated with FuelHandler, JanitorHandler, DeliveryAndHandling, CrankController, ProductHandler & Paycheck internals
-- Compatible with Roblox Luau & standard Lua 5.4 syntax checks

---------------------------------------
-- SERVICES
---------------------------------------
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local VirtualUser = game:GetService("VirtualUser")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")

local LocalPlayer = Players.LocalPlayer

---------------------------------------
-- CONSTANTS & CONFIGURATION
---------------------------------------
local CONFIG_FOLDER = "ZachServiceStation"
local MAX_HIGHLIGHTS = 25

local ESP_COLORS = {
	checkout = Color3.fromRGB(46, 204, 113),
	pump = Color3.fromRGB(243, 156, 18),
	clean = Color3.fromRGB(231, 76, 60),
	restock = Color3.fromRGB(52, 152, 219),
}

local BUSY_TASK_LOCKS = {
	RefuelingCar = true,
	RepairingPump = true,
	WashingWindshield = true,
	Cleaning = true,
	ThrowTrashbag = true,
	PlacingProducts = true,
	ScanningItems = true,
	DrinkingBloxBull = true,
}

local EXACT_PROMPT_CATEGORY = {
	Refuel = "pump",
	FinishFuel = "pump",
	RepairPump = "pump",
	CleanWindshield = "clean",
	CleaningKit = "clean",
	Clean = "clean",
	EmptyTrashbin = "clean",
	ThrowTrashbag = "clean",
	PickUp = "restock",
	StartScanning = "checkout",
	StopThief = "clean",
	BuyBloxBull = "clean",
}

local STATION_CATEGORY_ORDER = { "pump", "clean", "restock" }

local STATION_KEYWORDS = {
	pump = { "pump", "fuel", "gas", "refuel", "nozzle", "petrol", "bensin", "fill" },
	clean = { "trash", "garbage", "rubbish", "mop", "sweep", "clean", "spill", "mess", "litter", "dirt", "wipe", "sampah", "dumpster", "window", "toilet", "sink", "mirror", "solar" },
	restock = { "restock", "stock", "refill", "shelf", "shelves", "crate", "supply", "box", "rak", "pickup" },
}

---------------------------------------
-- STATE & LIFECYCLE
---------------------------------------
local Running = true
local Connections = {}

local AutoCashier = false
local CheckoutIdleExitDelay = 1.5
local AutoTeleport = true

local AutoPump = false
local AutoRepairPump = false
local AutoWashWindshield = false
local AutoClean = false
local AutoRestock = false
local AutoCrankMinigame = false
local AutoStartCrank = false
local CrankStartThreshold = 0.8
local CrankMinStamina = 25

local AutoStopThief = false
local AutoBuyBloxBull = false
local BloxBullMinStamina = 25
local AutoClaimPaycheck = false

local ShopConfig = {
	LowStockEnabled = false,
	LowStockPct = 25,
	TargetFillLowPct = 50,
	DiscountEnabled = false,
	MinDiscountPct = 15,
	TargetFillDiscountPct = 60,
	CatGeneral = true,
	CatFuel = true,
	CatGarage = false,
	MaxCyclePct = 60,
	BudgetGeneralPct = 40,
	BudgetFuelPct = 35,
	BudgetDiscountPct = 15,
	BudgetGaragePct = 10,
	BillsBufferPct = 120,
	ReserveMoney = 50,
	PaymentMode = "Station Only",
	QuickDelivery = false,
}

local AutoFarmPaused = false
local PromptEnabled = false
local AntiAfkEnabled = true

local EspEnabled = false
local EspCategories = {
	checkout = true,
	pump = true,
	clean = true,
	restock = true,
}

local StationDelay = 0.35
local CurrentWalkSpeed = 16

local TrackedPrompts = {}
local OriginalPrompts = {}
local ActiveHighlights = {}
local WindshieldAttemptCooldown = {}

local CrankRemote = nil
local CrankSessionId = nil
local CrankCyclePacket = nil
local LastCrankTappedCycle = 0
local CrankStartCooldown = 0
local CrankStopRequestedAt = 0

local RestockMinigameRemote = nil
local RestockSessionId = nil
local RestockSessionBypass = false
local RestockAutoManaged = false
local RestockCycles = {}
local RestockCycleBySeq = {}
local RestockRecoveryUntil = 0
local RestockStopRequestedAt = 0

local CheckoutMinigameRemote = nil
local CheckoutSessionId = nil
local CheckoutActiveRegister = nil
local CheckoutSessionBypass = false
local CheckoutIsIdle = false
local CheckoutVisualMode = nil
local CheckoutIdleSince = nil
local CheckoutStopRequestedAt = 0
local CheckoutStartCooldown = 0
local CheckoutAutoManaged = false
local CheckoutCycle = nil
local LastCheckoutAttemptSeq = 0
local ThiefCooldown = {}
local BloxBullCooldown = 0

local TimePayoutRemote = nil
local PaycheckReceiptRemote = nil
local PendingPaycheckTokens = {}
local QueuedPaycheckSet = {}
local ClaimedPaycheckTokens = {}
local PaycheckClaimInFlight = nil
local PaycheckClaimSentAt = 0
local PaycheckNextAttemptAt = 0
local PaycheckLastSyncAt = 0

local ShopState = {
	ShopFuncRemote = nil,
	CachedStatHolder = false,
	CachedGamemodeStats = false,
	OrderInFlight = false,
	OrderStartedAt = 0,
	OrderNextAttemptAt = 0,
	LastOrderSummary = "Belum ada order otomatis.",
	LastStatusRender = "",
	LastShiftRender = "",
	ShiftDay = nil,
	ShiftStartMoney = nil,
	ShiftOrderCount = 0,
	ShiftOrderCost = 0,
	ShiftProjectedRevenue = 0,
	ShiftProjectedGrossProfit = 0,
	StatusParagraph = nil,
	ProfitParagraph = nil,
}

local Stats = {
	Checkout = 0,
	Pump = 0,
	Clean = 0,
	Restock = 0,
	Crank = 0,
	Thief = 0,
	Paycheck = 0,
	Orders = 0,
}

local CurrentStatus = "Standby"
local LastStatusRender = ""

-- Forward UI references
local Rayfield
local Window
local StatusParagraph
local DebugResultParagraph
local AutoCashierToggle
local hasUrgentBloxBull
local ShopController = {}

local function trackConnection(conn)
	if conn then
		table.insert(Connections, conn)
	end
	return conn
end

---------------------------------------
-- CHARACTER & GAME STATE GUARDS
---------------------------------------
local function getCharacterParts()
	local character = LocalPlayer and LocalPlayer.Character
	if not character then
		return nil, nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not rootPart or humanoid.Health <= 0 then
		return nil, nil, nil
	end
	return character, humanoid, rootPart
end

local function getCharacterRootPart()
	local _, _, rootPart = getCharacterParts()
	return rootPart
end

local function isStationTransitioning()
	if Workspace:GetAttribute("StaticTransitioning") == true then
		return true
	end
	if Workspace:GetAttribute("Station_Renovating") == true then
		return true
	end
	return false
end

local function isPlayerBusy(rootPart)
	if CrankSessionId ~= nil then
		return true, "Cranking"
	end
	if CheckoutSessionId ~= nil then
		return true, "ScanningItems"
	end
	if RestockSessionId ~= nil then
		return true, "Restocking"
	end
	if rootPart and rootPart.Anchored == true then
		return true, "Anchored"
	end
	if ProximityPromptService and ProximityPromptService.Enabled == false then
		return true, "PromptLocked"
	end
	if LocalPlayer then
		local lock = LocalPlayer:GetAttribute("TaskLock")
		if lock and BUSY_TASK_LOCKS[lock] then
			return true, lock
		end
	end
	return false, nil
end

local function isCarryingTrash(character)
	return character ~= nil and character:GetAttribute("CarryingTrash") == true
end

local function getCarryingBox(character)
	if not character then
		return nil
	end
	return character:FindFirstChild("RestockBox")
end

local function getWorkCFrame(attachmentOrPart, fallbackPos)
	if attachmentOrPart then
		if attachmentOrPart:IsA("Attachment") then
			return attachmentOrPart.WorldCFrame + Vector3.new(0, 3, 0)
		elseif attachmentOrPart:IsA("BasePart") then
			return CFrame.new(attachmentOrPart.Position + Vector3.new(0, 3, 0))
		end
	end
	if fallbackPos then
		return CFrame.new(fallbackPos + Vector3.new(0, 3, 0))
	end
	return nil
end

---------------------------------------
-- PROMPT CACHE, GEOMETRY & CLASSIFICATION
---------------------------------------
local function isInsidePlayerCharacter(inst)
	local curr = inst and inst.Parent
	while curr and curr ~= Workspace do
		if Players:GetPlayerFromCharacter(curr) ~= nil then
			return true
		end
		curr = curr.Parent
	end
	return false
end

local function getPromptWorldPosition(prompt)
	if not prompt or not prompt.Parent then
		return nil
	end

	local parent = prompt.Parent
	if parent:IsA("Attachment") then
		return parent.WorldPosition
	elseif parent:IsA("BasePart") then
		return parent.Position
	elseif parent:IsA("Model") then
		local ok, pivot = pcall(function()
			return parent:GetPivot()
		end)
		if ok and pivot then
			return pivot.Position
		end
	end

	local curr = parent.Parent
	while curr and curr ~= Workspace do
		if curr:IsA("BasePart") then
			return curr.Position
		elseif curr:IsA("Model") then
			local ok, pivot = pcall(function()
				return curr:GetPivot()
			end)
			if ok and pivot then
				return pivot.Position
			end
		end
		curr = curr.Parent
	end

	return nil
end

local function getPromptAdornee(prompt)
	if not prompt or not prompt.Parent then
		return nil
	end

	local fallbackPart = nil
	local curr = prompt.Parent
	if curr:IsA("Attachment") then
		curr = curr.Parent
	end

	while curr and curr ~= Workspace do
		if curr:IsA("BasePart") and not fallbackPart then
			fallbackPart = curr
		elseif curr:IsA("Model") then
			local n = curr.Name
			if n ~= "Items" then
				return curr
			end
		end
		curr = curr.Parent
	end

	return fallbackPart
end

local function classifyPrompt(prompt)
	if not prompt or not prompt.Parent then
		return nil
	end
	if isInsidePlayerCharacter(prompt) then
		return nil
	end

	local exact = EXACT_PROMPT_CATEGORY[prompt.Name]
	if exact then
		return exact
	end

	local parts = {
		string.lower(prompt.ActionText or ""),
		string.lower(prompt.ObjectText or ""),
		string.lower(prompt.Name or ""),
	}

	local anc = prompt.Parent
	local depth = 0
	while anc and anc ~= Workspace and depth < 3 do
		table.insert(parts, string.lower(anc.Name or ""))
		anc = anc.Parent
		depth = depth + 1
	end

	local haystack = table.concat(parts, " ")
	for _, category in ipairs(STATION_CATEGORY_ORDER) do
		local keywords = STATION_KEYWORDS[category]
		for _, kw in ipairs(keywords) do
			if string.find(haystack, kw, 1, true) then
				return category
			end
		end
	end

	return nil
end

local function registerPrompt(inst)
	if inst and inst:IsA("ProximityPrompt") then
		TrackedPrompts[inst] = true
		if PromptEnabled then
			if OriginalPrompts[inst] == nil then
				OriginalPrompts[inst] = inst.HoldDuration
			end
			inst.HoldDuration = 0
		end
	end
end

local function unregisterPrompt(inst)
	if inst and inst:IsA("ProximityPrompt") then
		TrackedPrompts[inst] = nil
		OriginalPrompts[inst] = nil
	end
end

local function applyInstantPrompts()
	for prompt, _ in pairs(TrackedPrompts) do
		if prompt and prompt.Parent then
			if PromptEnabled then
				if OriginalPrompts[prompt] == nil then
					OriginalPrompts[prompt] = prompt.HoldDuration
				end
				prompt.HoldDuration = 0
			else
				if OriginalPrompts[prompt] ~= nil then
					prompt.HoldDuration = OriginalPrompts[prompt]
					OriginalPrompts[prompt] = nil
				end
			end
		else
			TrackedPrompts[prompt] = nil
			OriginalPrompts[prompt] = nil
		end
	end
end

local function restoreAllPrompts()
	for prompt, origDuration in pairs(OriginalPrompts) do
		if prompt and prompt.Parent then
			pcall(function()
				prompt.HoldDuration = origDuration
			end)
		end
	end
	OriginalPrompts = {}
end

local function safeFirePrompt(prompt)
	if not prompt or not prompt.Parent or not prompt.Enabled then
		return false
	end
	if ProximityPromptService and ProximityPromptService.Enabled == false then
		return false
	end
	if type(fireproximityprompt) ~= "function" then
		return false
	end
	local ok = pcall(fireproximityprompt, prompt)
	return ok
end

local function getTaggedSafe(tagName)
	local ok, res = pcall(function()
		return CollectionService:GetTagged(tagName)
	end)
	if ok and type(res) == "table" then
		return res
	end
	return {}
end

-- Seed prompt cache once and track changes incrementally
for _, desc in ipairs(Workspace:GetDescendants()) do
	registerPrompt(desc)
end

trackConnection(Workspace.DescendantAdded:Connect(function(desc)
	registerPrompt(desc)
end))

trackConnection(Workspace.DescendantRemoving:Connect(function(desc)
	unregisterPrompt(desc)
end))

---------------------------------------
-- UI HELPERS
---------------------------------------
local function getTotalActions()
	return Stats.Checkout + Stats.Pump + Stats.Clean + Stats.Restock + Stats.Crank + Stats.Thief + Stats.Paycheck + Stats.Orders
end

local function updateStatusUI(statusText)
	if statusText then
		CurrentStatus = statusText
	end
	local rendered = string.format(
		"Status: %s\nCheckout: %d | Pump: %d | Clean: %d | Restock: %d | Crank: %d | Thief: %d | Paycheck: %d | Orders: %d (Total: %d)",
		CurrentStatus,
		Stats.Checkout,
		Stats.Pump,
		Stats.Clean,
		Stats.Restock,
		Stats.Crank,
		Stats.Thief,
		Stats.Paycheck,
		Stats.Orders,
		getTotalActions()
	)
	if rendered ~= LastStatusRender then
		LastStatusRender = rendered
		if StatusParagraph and StatusParagraph.Set then
			pcall(function()
				StatusParagraph:Set({
					Title = "Status & Statistik",
					Content = rendered,
				})
			end)
		end
	end
end

---------------------------------------
-- MOVEMENT & TELEPORT HELPER
---------------------------------------
local function teleportIfAllowed(rootPart, targetCFrame, minDist)
	if not AutoTeleport or not rootPart or not targetCFrame then
		return false
	end
	if rootPart.Anchored == true then
		return false
	end
	local threshold = minDist or 2
	if (rootPart.Position - targetCFrame.Position).Magnitude > threshold then
		rootPart.CFrame = targetCFrame
		task.wait(0.15)
		return true
	end
	return false
end

local function isWithinDistance(rootPart, pos, maxDist)
	if not rootPart or not pos then
		return false
	end
	return (pos - rootPart.Position).Magnitude <= maxDist
end

---------------------------------------
-- FUEL HANDLER REAL INTEGRATION
---------------------------------------
local function hasEnoughFuelForCar(car, pump)
	if not pump then
		return true
	end
	local pumpType = pump:GetAttribute("Type")
	if pumpType == "Electricity" then
		return true
	end
	local dynamic = Workspace:FindFirstChild("Dynamic")
	local fuelTanks = dynamic and dynamic:FindFirstChild("FuelTanks")
	if fuelTanks and type(pumpType) == "string" then
		local available = tonumber(fuelTanks:GetAttribute(pumpType))
		local needed = tonumber(car:GetAttribute("RequiredFuel")) or 0
		if available ~= nil and available < needed then
			return false
		end
	end
	return true
end

local function findFinishFuelTarget(rootPart)
	local bestPrompt = nil
	local bestCF = nil
	local bestDist = math.huge

	for _, car in ipairs(getTaggedSafe("RefuelingCar")) do
		if car and car.Parent and car:IsDescendantOf(Workspace) then
			if car:GetAttribute("AwaitingFuelFinish") == true and not car:GetAttribute("RefuelDeparting") then
				local lid = car:FindFirstChild("Lid")
				local prompt = lid and lid:FindFirstChild("FinishFuel")
				if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then
					local pos = getPromptWorldPosition(prompt)
					if pos and rootPart then
						local dist = (pos - rootPart.Position).Magnitude
						local maxDist = (prompt.MaxActivationDistance or 7) + 2
						if AutoTeleport or dist <= maxDist then
							if dist < bestDist then
								local carRoot = car:FindFirstChild("Root")
								local pumpVal = carRoot and carRoot:FindFirstChild("Pump")
								local pump = pumpVal and pumpVal.Value
								local pumpRoot = pump and pump:FindFirstChild("Root")
								local workAtt = pumpRoot and pumpRoot:FindFirstChild("WorkPosition")
								bestDist = dist
								bestPrompt = prompt
								bestCF = getWorkCFrame(workAtt, pos)
							end
						end
					end
				end
			end
		end
	end

	return bestPrompt, bestCF, bestDist
end

local function findRefuelTarget(character, rootPart)
	if isCarryingTrash(character) then
		return nil, nil, math.huge
	end

	local bestPrompt = nil
	local bestCF = nil
	local bestDist = math.huge

	for _, car in ipairs(getTaggedSafe("RefuelingCar")) do
		if car and car.Parent and car:IsDescendantOf(Workspace) then
			if
				not car:GetAttribute("IsRefilling")
				and not car:GetAttribute("IsRefueld")
				and not car:GetAttribute("RefuelDeparting")
			then
				local lid = car:FindFirstChild("Lid")
				local prompt = lid and lid:FindFirstChild("Refuel")
				if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then
					local carRoot = car:FindFirstChild("Root")
					local pumpVal = carRoot and carRoot:FindFirstChild("Pump")
					local pump = pumpVal and pumpVal.Value

					local pumpReady = true
					if car:GetAttribute("EventIncidentId") ~= "GhostCar" and pump then
						if
							pump:GetAttribute("Broken") == true
							or pump:GetAttribute("PowerEnabled") == false
							or pump:GetAttribute("PowerPowered") ~= true
							or not hasEnoughFuelForCar(car, pump)
						then
							pumpReady = false
						end
					end

					if pumpReady then
						local pos = getPromptWorldPosition(prompt)
						if pos and rootPart then
							local dist = (pos - rootPart.Position).Magnitude
							local maxDist = (prompt.MaxActivationDistance or 7) + 2
							if AutoTeleport or dist <= maxDist then
								if dist < bestDist then
									local pumpRoot = pump and pump:FindFirstChild("Root")
									local workAtt = pumpRoot and pumpRoot:FindFirstChild("WorkPosition")
									bestDist = dist
									bestPrompt = prompt
									bestCF = getWorkCFrame(workAtt, pos)
								end
							end
						end
					end
				end
			end
		end
	end

	return bestPrompt, bestCF, bestDist
end

local function findRepairPumpTarget(character, rootPart)
	if isCarryingTrash(character) then
		return nil, nil, math.huge
	end

	local bestPrompt = nil
	local bestCF = nil
	local bestDist = math.huge

	for _, pump in ipairs(getTaggedSafe("FuelPump")) do
		if pump and pump.Parent and pump:IsDescendantOf(Workspace) and pump:GetAttribute("Broken") == true then
			local prompt = pump:FindFirstChild("RepairPump", true)
			if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then
				local pos = getPromptWorldPosition(prompt)
				if pos and rootPart then
					local dist = (pos - rootPart.Position).Magnitude
					local maxDist = (prompt.MaxActivationDistance or 7) + 2
					if AutoTeleport or dist <= maxDist then
						if dist < bestDist then
							local pumpRoot = pump:FindFirstChild("Root")
							local workAtt = pumpRoot and pumpRoot:FindFirstChild("WorkPosition")
							bestDist = dist
							bestPrompt = prompt
							bestCF = getWorkCFrame(workAtt, pos)
						end
					end
				end
			end
		end
	end

	return bestPrompt, bestCF, bestDist
end

local function findCleaningKitPrompt(rootPart)
	local bestPrompt = nil
	local bestPos = nil
	local bestDist = math.huge

	for prompt, _ in pairs(TrackedPrompts) do
		if prompt and prompt.Parent and prompt.Enabled and prompt.Name == "CleaningKit" then
			local pos = getPromptWorldPosition(prompt)
			if pos and rootPart then
				local dist = (pos - rootPart.Position).Magnitude
				local maxDist = (prompt.MaxActivationDistance or 7) + 2
				if AutoTeleport or dist <= maxDist then
					if dist < bestDist then
						bestDist = dist
						bestPrompt = prompt
						bestPos = pos
					end
				end
			end
		end
	end

	return bestPrompt, bestPos, bestDist
end

local function findWindshieldTarget(character, rootPart)
	if isCarryingTrash(character) or getCarryingBox(character) ~= nil then
		return nil, nil, nil, math.huge
	end

	local now = os.clock()
	local bestCar = nil
	local bestPrompt = nil
	local bestCF = nil
	local bestDist = math.huge

	for _, car in ipairs(getTaggedSafe("RefuelingCar")) do
		if car and car.Parent and car:IsDescendantOf(Workspace) then
			local cd = WindshieldAttemptCooldown[car]
			if
				(not cd or now >= cd)
				and not car:GetAttribute("IsWindshieldWashing")
				and not car:GetAttribute("WindshieldWashed")
				and not car:GetAttribute("RefuelDeparting")
			then
				local washWin = car:FindFirstChild("WashWindow", true)
				local prompt = washWin and washWin:FindFirstChild("CleanWindshield")
				if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then
					local pos = getPromptWorldPosition(prompt)
					if pos and rootPart then
						local dist = (pos - rootPart.Position).Magnitude
						local maxDist = (prompt.MaxActivationDistance or 7) + 2
						if AutoTeleport or dist <= maxDist then
							if dist < bestDist then
								local carRoot = car:FindFirstChild("Root")
								local workAtt = carRoot and carRoot:FindFirstChild("WashWindow_Pos")
								bestDist = dist
								bestCar = car
								bestPrompt = prompt
								bestCF = getWorkCFrame(workAtt, pos)
							end
						end
					end
				end
			end
		end
	end

	return bestCar, bestPrompt, bestCF, bestDist
end

local function runPumpStep(character, rootPart)
	local finishPrompt, finishCF = findFinishFuelTarget(rootPart)
	if finishPrompt and finishCF then
		updateStatusUI("Mengembalikan Nozzle (FinishFuel)")
		teleportIfAllowed(rootPart, finishCF, 5)
		if safeFirePrompt(finishPrompt) then
			Stats.Pump = Stats.Pump + 1
			updateStatusUI("FinishFuel")
			task.wait(StationDelay)
			return true
		end
	end

	local refuelPrompt, refuelCF = findRefuelTarget(character, rootPart)
	if refuelPrompt and refuelCF then
		updateStatusUI("Mengisi Bensin (Refuel)")
		teleportIfAllowed(rootPart, refuelCF, 5)
		if safeFirePrompt(refuelPrompt) then
			Stats.Pump = Stats.Pump + 1
			updateStatusUI("Refueling Car")
			task.wait(math.max(0.25, StationDelay))
			return true
		end
	end

	return false
end

local function runRepairPumpStep(character, rootPart)
	local repairPrompt, repairCF = findRepairPumpTarget(character, rootPart)
	if repairPrompt and repairCF then
		updateStatusUI("Memperbaiki Pompa (RepairPump)")
		teleportIfAllowed(rootPart, repairCF, 5)
		if safeFirePrompt(repairPrompt) then
			Stats.Pump = Stats.Pump + 1
			updateStatusUI("Repairing Pump")
			task.wait(math.max(0.25, StationDelay))
			return true
		end
	end
	return false
end

local function runWindshieldStep(character, rootPart)
	local car, prompt, workCF = findWindshieldTarget(character, rootPart)
	if not car or not prompt or not workCF then
		return false
	end

	if character:GetAttribute("GotWindshieldCleaningKit") ~= true then
		local kitPrompt, kitPos = findCleaningKitPrompt(rootPart)
		if kitPrompt and kitPos then
			updateStatusUI("Mengambil CleaningKit")
			teleportIfAllowed(rootPart, CFrame.new(kitPos + Vector3.new(0, 3, 0)), 5)
			if safeFirePrompt(kitPrompt) then
				task.wait(0.25)
				return true
			end
		else
			WindshieldAttemptCooldown[car] = os.clock() + 10
		end
	end

	updateStatusUI("Mencuci Kaca Mobil")
	teleportIfAllowed(rootPart, workCF, 5)
	if safeFirePrompt(prompt) then
		Stats.Clean = Stats.Clean + 1
		updateStatusUI("Washing Windshield")
		task.wait(math.max(0.25, StationDelay))
		return true
	end

	return false
end

---------------------------------------
-- JANITOR HANDLER REAL INTEGRATION
---------------------------------------
local function isToiletInUse()
	local dynamic = Workspace:FindFirstChild("Dynamic")
	local station = dynamic and dynamic:FindFirstChild("Station")
	local toilet = station and station:FindFirstChild("Toilet")
	if toilet and toilet:GetAttribute("InUse") == true then
		return true
	end
	return false
end

local function findDumpsterTarget(rootPart)
	local bestPrompt = nil
	local bestCF = nil
	local bestDist = math.huge

	for _, dumpster in ipairs(getTaggedSafe("Dumpster")) do
		if dumpster and dumpster.Parent and dumpster:IsDescendantOf(Workspace) then
			if not dumpster:GetAttribute("InUse") then
				local prompt = dumpster:FindFirstChild("ThrowTrashbag", true)
				if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then
					local pos = getPromptWorldPosition(prompt)
					if pos and rootPart then
						local dist = (pos - rootPart.Position).Magnitude
						local maxDist = (prompt.MaxActivationDistance or 8) + 2
						if AutoTeleport or dist <= maxDist then
							if dist < bestDist then
								local workAtt = dumpster:FindFirstChild("WorkPosition") or dumpster:FindFirstChild("WorkPosition", true)
								bestDist = dist
								bestPrompt = prompt
								bestCF = getWorkCFrame(workAtt, pos)
							end
						end
					end
				end
			end
		end
	end

	return bestPrompt, bestCF, bestDist
end

local function findTrashBinTarget(character, rootPart)
	if getCarryingBox(character) ~= nil then
		return nil, nil, math.huge
	end

	local bestPrompt = nil
	local bestCF = nil
	local bestDist = math.huge

	for _, bin in ipairs(getTaggedSafe("TrashBin")) do
		if bin and bin.Parent and bin:IsDescendantOf(Workspace) then
			local stateVal = tonumber(bin:GetAttribute("State")) or 0
			if not bin:GetAttribute("IsEmptying") and stateVal >= 0.2 then
				local binRoot = bin:FindFirstChild("Root")
				local prompt = binRoot and binRoot:FindFirstChild("EmptyTrashbin")
				if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then
					local pos = getPromptWorldPosition(prompt)
					if pos and rootPart then
						local dist = (pos - rootPart.Position).Magnitude
						local maxDist = (prompt.MaxActivationDistance or 7) + 2
						if AutoTeleport or dist <= maxDist then
							if dist < bestDist then
								local workAtt = binRoot:FindFirstChild("WorkPosition")
								bestDist = dist
								bestPrompt = prompt
								bestCF = getWorkCFrame(workAtt, pos)
							end
						end
					end
				end
			end
		end
	end

	return bestPrompt, bestCF, bestDist
end

local function getDynamicMinDirt(folderName)
	local dynamic = Workspace:FindFirstChild("Dynamic")
	if not dynamic then
		return 0.1
	end
	if folderName == "Windows" then
		local station = dynamic:FindFirstChild("Station")
		local winFolder = station and station:FindFirstChild("Windows")
		if winFolder then
			return tonumber(winFolder:GetAttribute("MinDirtToClean")) or 0.1
		end
	elseif folderName == "SolarPanels" then
		local solarFolder = dynamic:FindFirstChild("SolarPanels")
		if solarFolder then
			return tonumber(solarFolder:GetAttribute("MinDirtToClean")) or 0.1
		end
	end
	return 0.1
end

local function isCleanPromptValid(prompt)
	if not prompt or not prompt.Parent or not prompt.Enabled or prompt.Name ~= "Clean" then
		return false
	end

	local objText = prompt.ObjectText or ""
	if objText == "Mud Pile" or objText == "Puddle" or objText == "Dirt Stain" then
		return prompt.Parent:GetAttribute("InProgress") ~= true
	elseif objText == "Dirty Window" then
		local minDirt = getDynamicMinDirt("Windows")
		local part = prompt:FindFirstAncestorWhichIsA("BasePart")
		local sand = part and part:FindFirstChild("Sand")
		if sand then
			return sand.Transparency < (1 - minDirt)
		end
		return true
	elseif objText == "Clean Solar Panel" then
		local minDirt = getDynamicMinDirt("SolarPanels")
		local model = prompt:FindFirstAncestorOfClass("Model")
		if model then
			local panel = model:FindFirstChild("Panel")
			local dirt = model:FindFirstChild("Dirt")
			if panel and dirt then
				return panel.Transparency == 0 and dirt.Transparency < (1 - minDirt)
			end
		end
		return true
	elseif objText == "Customer Toilet" or objText == "Customer Sink" or objText == "Customer Mirror" then
		if isToiletInUse() then
			return false
		end
		local model = prompt.Parent and prompt.Parent.Parent
		local dirt = model and model:FindFirstChild("Dirt")
		if dirt then
			return dirt.Transparency < 0.9
		end
		return true
	end

	return true
end

local function getCleanWorkCFrame(prompt)
	local curr = prompt and prompt.Parent
	local depth = 0
	while curr and curr ~= Workspace and depth < 3 do
		local wp = curr:FindFirstChild("WorkPosition") or curr:FindFirstChild("WorkPos")
		if wp and wp:IsA("Attachment") then
			return getWorkCFrame(wp, nil)
		end
		local root = curr:FindFirstChild("Root")
		if root then
			local rwp = root:FindFirstChild("WorkPosition") or root:FindFirstChild("WorkPos")
			if rwp and rwp:IsA("Attachment") then
				return getWorkCFrame(rwp, nil)
			end
		end
		curr = curr.Parent
		depth = depth + 1
	end
	return getWorkCFrame(nil, getPromptWorldPosition(prompt))
end

local function findCleanTarget(character, rootPart)
	if isCarryingTrash(character) then
		return nil, nil, math.huge
	end

	local bestPrompt = nil
	local bestCF = nil
	local bestDist = math.huge

	for prompt, _ in pairs(TrackedPrompts) do
		if isCleanPromptValid(prompt) then
			local pos = getPromptWorldPosition(prompt)
			if pos and rootPart then
				local dist = (pos - rootPart.Position).Magnitude
				local maxDist = (prompt.MaxActivationDistance or 7) + 2
				if AutoTeleport or dist <= maxDist then
					if dist < bestDist then
						bestDist = dist
						bestPrompt = prompt
						bestCF = getCleanWorkCFrame(prompt)
					end
				end
			end
		end
	end

	return bestPrompt, bestCF, bestDist
end

local function runDisposeTrashStep(character, rootPart)
	if not isCarryingTrash(character) then
		return false
	end

	local amount = tonumber(character:GetAttribute("CarryingTrash_Amount")) or 1
	if amount < 2 then
		local binPrompt, binCF = findTrashBinTarget(character, rootPart)
		if binPrompt and binCF then
			updateStatusUI("Mengambil Sampah (" .. tostring(amount) .. "/2)")
			teleportIfAllowed(rootPart, binCF, 5)
			if safeFirePrompt(binPrompt) then
				Stats.Clean = Stats.Clean + 1
				updateStatusUI("EmptyTrashbin")
				task.wait(math.max(0.25, StationDelay))
				return true
			end
		end
	end

	local dumpPrompt, dumpCF = findDumpsterTarget(rootPart)
	if dumpPrompt and dumpCF then
		updateStatusUI("Membuang Sampah ke Dumpster")
		teleportIfAllowed(rootPart, dumpCF, 5)
		if safeFirePrompt(dumpPrompt) then
			Stats.Clean = Stats.Clean + 1
			updateStatusUI("ThrowTrashbag")
			task.wait(math.max(0.25, StationDelay))
			return true
		end
	end

	return false
end

local function runJanitorStep(character, rootPart)
	if isCarryingTrash(character) then
		return runDisposeTrashStep(character, rootPart)
	end

	local cleanPrompt, cleanCF = findCleanTarget(character, rootPart)
	if cleanPrompt and cleanCF then
		local objLabel = cleanPrompt.ObjectText
		if not objLabel or objLabel == "" then
			objLabel = "Area Stasiun"
		end
		updateStatusUI("Membersihkan " .. objLabel)
		teleportIfAllowed(rootPart, cleanCF, 5)
		if safeFirePrompt(cleanPrompt) then
			Stats.Clean = Stats.Clean + 1
			updateStatusUI("Cleaning " .. objLabel)
			task.wait(math.max(0.25, StationDelay))
			return true
		end
	end

	local binPrompt, binCF = findTrashBinTarget(character, rootPart)
	if binPrompt and binCF then
		updateStatusUI("Mengosongkan Tong Sampah")
		teleportIfAllowed(rootPart, binCF, 5)
		if safeFirePrompt(binPrompt) then
			Stats.Clean = Stats.Clean + 1
			updateStatusUI("EmptyTrashbin")
			task.wait(math.max(0.25, StationDelay))
			return true
		end
	end

	return false
end

---------------------------------------
-- DELIVERY & RESTOCK REAL INTEGRATION
---------------------------------------
local function getBoxFunc()
	if not ReplicatedStorage then
		return nil
	end
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotes then
		return nil
	end
	return remotes:FindFirstChild("BoxFunc")
end

local function findBoxForProduct(productName, rootPart)
	local bestBox = nil
	local bestPrompt = nil
	local bestPos = nil
	local bestDist = math.huge

	local boxGroups = { "StorageBox", "DeliveryBox" }
	for _, tagName in ipairs(boxGroups) do
		for _, box in ipairs(getTaggedSafe(tagName)) do
			if box and box.Parent and box:IsDescendantOf(Workspace) then
				if
					box:GetAttribute("DisplayOnly") ~= true
					and box:GetAttribute("Content") == productName
					and (tonumber(box:GetAttribute("Amount")) or 0) > 0
					and box.Parent:GetAttribute("Locked") ~= true
				then
					local proxPos = box:FindFirstChild("ProximityPos")
					local pickPrompt = (proxPos and proxPos:FindFirstChild("PickUp")) or box:FindFirstChild("PickUp", true)
					if pickPrompt and pickPrompt:IsA("ProximityPrompt") and pickPrompt.Enabled then
						local pos = getPromptWorldPosition(pickPrompt)
						if pos and rootPart then
							local dist = (pos - rootPart.Position).Magnitude
							if AutoTeleport or dist <= 14 then
								if dist < bestDist then
									bestDist = dist
									bestBox = box
									bestPrompt = pickPrompt
									bestPos = pos
								end
							end
						end
					end
				end
			end
		end
	end

	return bestBox, bestPrompt, bestPos, bestDist
end

local function findShelfSurfaceNeedingStock(preferredProduct, rootPart)
	local shelves = getTaggedSafe("Shelf")
	if #shelves == 0 then
		local dynamic = Workspace:FindFirstChild("Dynamic")
		local shelvesFolder = dynamic and dynamic:FindFirstChild("Shelves")
		if shelvesFolder then
			shelves = shelvesFolder:GetChildren()
		end
	end

	local tutorialMode = Workspace:GetAttribute("TutorialMode") == true
	local bestShelf = nil
	local bestPart = nil
	local bestProd = nil
	local bestDist = math.huge

	for _, shelf in ipairs(shelves) do
		if shelf and shelf.Parent and shelf:IsDescendantOf(Workspace) then
			local skipTutorial = tutorialMode and shelf:GetAttribute("TutorialTaskComplete") == true
			if not skipTutorial and shelf:GetAttribute("Category") ~= "Garage" then
				for _, child in ipairs(shelf:GetChildren()) do
					if child:IsA("BasePart") and string.match(child.Name, "^Valid_") then
						if child:GetAttribute("Category") ~= "Garage" then
							local prod = child:GetAttribute("CurrentProduct")
							local amt = tonumber(child:GetAttribute("Amount")) or 0
							local maxCap = tonumber(child:GetAttribute("Max")) or 0
							if type(prod) == "string" and prod ~= "" and maxCap > 0 and amt < maxCap then
								local matchesPref = (preferredProduct == nil) or (prod == preferredProduct)
								if matchesPref then
									local dist = rootPart and (child.Position - rootPart.Position).Magnitude or math.huge
									if AutoTeleport or dist <= 14 then
										local hasSupply = (preferredProduct ~= nil) or (findBoxForProduct(prod, rootPart) ~= nil)
										if hasSupply and dist < bestDist then
											bestDist = dist
											bestShelf = shelf
											bestPart = child
											bestProd = prod
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end

	return bestShelf, bestPart, bestProd, bestDist
end

local function removeRestockCycle(seq)
	RestockCycleBySeq[seq] = nil
	for i = #RestockCycles, 1, -1 do
		if RestockCycles[i].Sequence == seq then
			table.remove(RestockCycles, i)
		end
	end
end

local function resetRestockSessionState()
	RestockSessionId = nil
	RestockSessionBypass = false
	RestockAutoManaged = false
	RestockCycles = {}
	RestockCycleBySeq = {}
	RestockRecoveryUntil = 0
	RestockStopRequestedAt = 0
end

local function onRestockMinigameEvent(action, payload)
	if not Running then
		return
	end

	if action == "Session" then
		if type(payload) == "table" and type(payload.Id) == "string" and payload.Id ~= "" then
			RestockSessionId = payload.Id
			RestockSessionBypass = (payload.Bypass == true)
			RestockCycles = {}
			RestockCycleBySeq = {}
			RestockRecoveryUntil = 0
			RestockStopRequestedAt = 0
			if AutoRestock then
				RestockAutoManaged = true
			else
				RestockAutoManaged = false
			end
		end
		return
	end

	if type(payload) ~= "table" or not RestockSessionId or payload.Id ~= RestockSessionId then
		return
	end

	if action == "Cycle" then
		if not RestockSessionBypass and type(payload.Sequence) == "number" and not RestockCycleBySeq[payload.Sequence] then
			local entry = {
				Sequence = payload.Sequence,
				StartTime = tonumber(payload.StartTime) or 0,
				HitStart = tonumber(payload.HitStart),
				HitEnd = tonumber(payload.HitEnd),
				TargetTime = tonumber(payload.TargetTime),
				EndTime = tonumber(payload.EndTime),
				Deadline = tonumber(payload.Deadline),
				Attempted = false,
				Closed = false,
			}
			RestockCycleBySeq[payload.Sequence] = entry
			table.insert(RestockCycles, entry)
		end
	elseif action == "Result" then
		local entry = RestockCycleBySeq[payload.Sequence]
		if entry then
			entry.Closed = true
			entry.Attempted = true
			removeRestockCycle(payload.Sequence)
		end
		if payload.Hit == true then
			updateStatusUI(string.format("Restock Minigame (%s/%s)", tostring(payload.Placed or "?"), tostring(payload.Total or "?")))
		end
	elseif action == "Recovery" then
		local entry = RestockCycleBySeq[payload.Sequence]
		if entry then
			entry.Closed = true
			removeRestockCycle(payload.Sequence)
		end
	elseif action == "InputRecovery" then
		local endTime = tonumber(payload.EndTime)
		if endTime and endTime == endTime and math.abs(endTime) < math.huge then
			RestockRecoveryUntil = math.max(RestockRecoveryUntil, endTime)
		end
	elseif action == "End" then
		resetRestockSessionState()
	end
end

local function ensureRestockMinigameRemoteBound()
	if RestockMinigameRemote and RestockMinigameRemote.Parent then
		return RestockMinigameRemote
	end
	if not ReplicatedStorage then
		return nil
	end
	local dh = ReplicatedStorage:FindFirstChild("DeliveryAndHandling", true)
	local mg = dh and dh:FindFirstChild("Minigame")
	local remote = mg and mg:FindFirstChild("MinigameRemote")
	if remote and remote:IsA("RemoteEvent") then
		RestockMinigameRemote = remote
		trackConnection(remote.OnClientEvent:Connect(onRestockMinigameEvent))
		return remote
	end
	return nil
end

local function stopRestockSession(force)
	if not RestockSessionId or not RestockMinigameRemote or not RestockMinigameRemote.FireServer then
		return false
	end
	local now = os.clock()
	if not force and (now - RestockStopRequestedAt) < 0.6 then
		return false
	end
	RestockStopRequestedAt = now
	pcall(function()
		RestockMinigameRemote:FireServer("Stop", RestockSessionId)
	end)
	return true
end

local function stepAutoRestockMinigame()
	if not Running or not RestockSessionId or not RestockMinigameRemote then
		return
	end

	-- Preempt immediately if Urgent BloxBull is needed while PlaceAtShelf yields scheduler
	if hasUrgentBloxBull then
		local character, _, rootPart = getCharacterParts()
		if character and rootPart and hasUrgentBloxBull(character, rootPart) then
			stopRestockSession(false)
			updateStatusUI("Stamina Rendah -> Stop Restock untuk BloxBull")
			return
		end
	end

	-- Single-toggle + automatic Gamepass (Bypass) detection
	if not AutoRestock or AutoFarmPaused or RestockSessionBypass then
		return
	end

	local now = Workspace:GetServerTimeNow()
	if now + 1e-6 < RestockRecoveryUntil then
		return
	end

	local bestEntry = nil
	local bestHitCenter = math.huge
	for i = #RestockCycles, 1, -1 do
		local entry = RestockCycles[i]
		local expired = entry.Closed
			or (entry.Deadline and now > entry.Deadline)
			or (entry.HitEnd and now > entry.HitEnd)
		if expired then
			RestockCycleBySeq[entry.Sequence] = nil
			table.remove(RestockCycles, i)
		elseif not entry.Attempted and entry.HitStart and entry.HitEnd and entry.HitEnd > entry.HitStart then
			local hitCenter = (entry.HitStart + entry.HitEnd) * 0.5
			if entry.TargetTime and entry.TargetTime >= entry.HitStart and entry.TargetTime <= entry.HitEnd then
				hitCenter = entry.TargetTime
			end
			if now >= hitCenter and now <= entry.HitEnd then
				if (hitCenter < bestHitCenter) or (hitCenter == bestHitCenter and bestEntry and entry.Sequence < bestEntry.Sequence) then
					bestHitCenter = hitCenter
					bestEntry = entry
				end
			end
		end
	end

	if bestEntry then
		bestEntry.Attempted = true
		pcall(function()
			RestockMinigameRemote:FireServer("Attempt", RestockSessionId, bestEntry.Sequence, now)
		end)
	end
end

ensureRestockMinigameRemoteBound()
if RunService and RunService.Heartbeat then
	trackConnection(RunService.Heartbeat:Connect(stepAutoRestockMinigame))
end

local function runRestockStep(character, rootPart)
	if isCarryingTrash(character) or RestockSessionId ~= nil then
		return false
	end

	local carryBox = getCarryingBox(character)
	if carryBox then
		local content = carryBox:GetAttribute("Content")
		local amt = tonumber(carryBox:GetAttribute("Amount")) or 0
		if type(content) == "string" and content ~= "" and amt > 0 then
			local shelf, validPart = findShelfSurfaceNeedingStock(content, rootPart)
			if not shelf or not validPart then
				return false
			end

			updateStatusUI("Restocking " .. content)
			teleportIfAllowed(rootPart, CFrame.new(validPart.Position + Vector3.new(0, 2, 0)), 10)
			if not isWithinDistance(rootPart, validPart.Position, 14) then
				return false
			end

			local boxFunc = getBoxFunc()
			if boxFunc and boxFunc.InvokeServer then
				RestockAutoManaged = true
				local ok, res = pcall(function()
					return boxFunc:InvokeServer("PlaceAtShelf", { shelf, validPart })
				end)
				if ok and res ~= false then
					Stats.Restock = Stats.Restock + 1
					updateStatusUI("Restocked " .. content)
					task.wait(StationDelay)
					return true
				end
			end
			return false
		end
	end

	-- Stage 1: find shelf surface needing stock & matching StorageBox/DeliveryBox
	local _, _, prod = findShelfSurfaceNeedingStock(nil, rootPart)
	if not prod then
		return false
	end

	local box, pickPrompt, boxPos = findBoxForProduct(prod, rootPart)
	if not box or not pickPrompt or not boxPos then
		return false
	end

	updateStatusUI("Mengambil Box " .. prod)
	teleportIfAllowed(rootPart, CFrame.new(boxPos + Vector3.new(0, 2, 0)), 6)
	if safeFirePrompt(pickPrompt) then
		task.wait(math.max(0.25, StationDelay))
		return true
	end

	return false
end

---------------------------------------
-- CRANK GENERATOR INTEGRATION
---------------------------------------
local function isValidCrankCycle(pkt)
	if type(pkt) ~= "table" or pkt.Protocol ~= 4 then
		return false
	end
	if type(pkt.Id) ~= "number" or type(pkt.Cycle) ~= "number" or pkt.Cycle < 1 then
		return false
	end
	if type(pkt.CycleStart) ~= "number" or type(pkt.Duration) ~= "number" or pkt.Duration <= 0 then
		return false
	end
	if type(pkt.TargetAngle) ~= "number" or pkt.TargetAngle < 0 or pkt.TargetAngle > 360 then
		return false
	end
	if type(pkt.Config) ~= "table" or type(pkt.Config.SkillWindowDegrees) ~= "number" or pkt.Config.SkillWindowDegrees <= 0 then
		return false
	end
	return true
end

local function onCrankClientEvent(action, payload)
	if not Running or type(payload) ~= "table" then
		return
	end

	if action == "Open" then
		if payload.Protocol == 4 and type(payload.Id) == "number" then
			CrankSessionId = payload.Id
			CrankCyclePacket = nil
			LastCrankTappedCycle = 0
			CrankStopRequestedAt = 0
		end
	elseif action == "Started" or action == "Cycle" then
		if payload.Id == CrankSessionId and isValidCrankCycle(payload) then
			if CrankCyclePacket and payload.Cycle == CrankCyclePacket.Cycle and payload.CycleStart == CrankCyclePacket.CycleStart and not payload.NextCycle then
				payload.NextCycle = CrankCyclePacket.NextCycle
			end
			if payload.Resynced then
				LastCrankTappedCycle = 0
			end
			CrankCyclePacket = payload
		end
	elseif action == "Feedback" then
		if
			payload.Id == CrankSessionId
			and CrankCyclePacket
			and payload.Cycle == CrankCyclePacket.Cycle
			and isValidCrankCycle(payload.NextCycle)
			and payload.NextCycle.Id == CrankSessionId
			and payload.NextCycle.Cycle == CrankCyclePacket.Cycle + 1
		then
			CrankCyclePacket.NextCycle = payload.NextCycle
		end
	elseif action == "Stopped" then
		if payload.Id == nil or payload.Id == CrankSessionId then
			CrankSessionId = nil
			CrankCyclePacket = nil
			LastCrankTappedCycle = 0
			CrankStopRequestedAt = 0
			if payload.Reason == "NoEnergy" then
				CrankStartCooldown = os.clock() + 12
			elseif payload.Reason == "BatteryFull" then
				CrankStartCooldown = os.clock() + 5
			else
				CrankStartCooldown = os.clock() + 2
			end
		end
	end
end

local function ensureCrankRemoteBound()
	if CrankRemote and CrankRemote.Parent then
		return CrankRemote
	end
	if not ReplicatedStorage then
		return nil
	end
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild("CrankGenerator")
	if remote and remote:IsA("RemoteEvent") then
		CrankRemote = remote
		trackConnection(remote.OnClientEvent:Connect(onCrankClientEvent))
		return remote
	end
	return nil
end

local function stepAutoCrankMinigame()
	if not Running or not AutoCrankMinigame or not CrankSessionId or not CrankCyclePacket or not CrankRemote then
		return
	end

	local now = Workspace:GetServerTimeNow()
	local pkt = CrankCyclePacket
	if
		isValidCrankCycle(pkt.NextCycle)
		and pkt.NextCycle.Id == pkt.Id
		and pkt.NextCycle.Cycle == pkt.Cycle + 1
		and now >= pkt.NextCycle.CycleStart
	then
		pkt = pkt.NextCycle
	end

	if LastCrankTappedCycle == pkt.Cycle then
		return
	end

	local progress = (now - pkt.CycleStart) / pkt.Duration
	if progress < 0 or progress >= 1 then
		return
	end

	local angle = progress * 360 - 180
	local target = pkt.TargetAngle - 180
	local halfWindow = (pkt.Config.SkillWindowDegrees or 20) / 2
	local diff = math.abs(angle - target)

	if diff <= halfWindow * 0.45 or (angle >= target and diff <= halfWindow * 0.9) then
		LastCrankTappedCycle = pkt.Cycle
		local ok = pcall(function()
			CrankRemote:FireServer("Tap", CrankSessionId, pkt.Cycle, now)
		end)
		if ok then
			Stats.Crank = Stats.Crank + 1
			updateStatusUI("Cranking Generator (Cycle " .. tostring(pkt.Cycle) .. ")")
		end
	end
end

ensureCrankRemoteBound()
if RunService and RunService.Heartbeat then
	trackConnection(RunService.Heartbeat:Connect(stepAutoCrankMinigame))
end

local function stopCrankSession(force)
	if not CrankSessionId or not CrankRemote or not CrankRemote.FireServer then
		return false
	end
	local now = os.clock()
	if not force and (now - CrankStopRequestedAt) < 0.6 then
		return false
	end
	CrankStopRequestedAt = now
	pcall(function()
		CrankRemote:FireServer("Stop", CrankSessionId)
	end)
	return true
end

local function needsElectricityCrank()
	if os.clock() < CrankStartCooldown then
		return false
	end
	local dynamic = Workspace:FindFirstChild("Dynamic")
	local fuelTanks = dynamic and dynamic:FindFirstChild("FuelTanks")
	if not fuelTanks then
		return false
	end
	local elec = tonumber(fuelTanks:GetAttribute("Electricity"))
	local elecMax = tonumber(fuelTanks:GetAttribute("Electricity_Max"))
	if not elec or not elecMax or elecMax <= 0 then
		return false
	end
	if (elec / elecMax) >= CrankStartThreshold or elec >= elecMax then
		return false
	end
	if LocalPlayer then
		local stamina = tonumber(LocalPlayer:GetAttribute("Stamina"))
		if stamina ~= nil and stamina < CrankMinStamina then
			return false
		end
	end
	return true
end

local function isCrankGeneratorPrompt(prompt)
	if not prompt or not prompt.Parent or not prompt.Enabled then
		return false, false
	end
	if isInsidePlayerCharacter(prompt) then
		return false, false
	end

	local curr = prompt.Parent
	local depth = 0
	while curr and curr ~= Workspace and depth < 3 do
		if string.find(curr.Name, "FuelStorage_Cranker", 1, true) then
			local isUpgraded = string.find(curr.Name, "Upgraded", 1, true) ~= nil
			return true, isUpgraded
		end
		curr = curr.Parent
		depth = depth + 1
	end

	local combined = string.lower(
		(prompt.Name or "") .. " " .. (prompt.ActionText or "") .. " " .. (prompt.ObjectText or "")
	)
	if string.find(combined, "crank", 1, true) then
		return true, false
	end

	return false, false
end

local function findCrankGeneratorTarget(character, rootPart)
	if isCarryingTrash(character) or getCarryingBox(character) ~= nil then
		return nil, nil, math.huge
	end

	local bestPrompt = nil
	local bestCF = nil
	local bestUpgraded = false
	local bestDist = math.huge

	for prompt, _ in pairs(TrackedPrompts) do
		local isMatch, isUpgraded = isCrankGeneratorPrompt(prompt)
		if isMatch then
			local pos = getPromptWorldPosition(prompt)
			if pos and rootPart then
				local dist = (pos - rootPart.Position).Magnitude
				local maxDist = (prompt.MaxActivationDistance or 8) + 2
				if AutoTeleport or dist <= maxDist then
					local betterTier = isUpgraded and not bestUpgraded
					local sameTierCloser = (isUpgraded == bestUpgraded) and (dist < bestDist)
					if betterTier or sameTierCloser then
						bestUpgraded = isUpgraded
						bestDist = dist
						bestPrompt = prompt
						bestCF = getCleanWorkCFrame(prompt)
					end
				end
			end
		end
	end

	return bestPrompt, bestCF, bestDist
end

local function runAutoStartCrankStep(character, rootPart)
	if not AutoStartCrank or CrankSessionId ~= nil or not needsElectricityCrank() then
		return false
	end

	local prompt, workCF = findCrankGeneratorTarget(character, rootPart)
	if not prompt or not workCF then
		return false
	end

	updateStatusUI("Memulai Crank Generator")
	teleportIfAllowed(rootPart, workCF, 5)
	if safeFirePrompt(prompt) then
		CrankStartCooldown = os.clock() + 1.5
		task.wait(0.25)
		return true
	end

	return false
end

---------------------------------------
-- PRODUCT HANDLER INTEGRATION (CHECKOUT, THIEF & BLOXBULL)
---------------------------------------
local function getMainRemote()
	if not ReplicatedStorage then
		return nil
	end
	return ReplicatedStorage:FindFirstChild("Remote")
end

local function onCheckoutMinigameEvent(action, payload)
	if not Running or type(payload) ~= "table" then
		return
	end

	if action == "Session" then
		if payload.Register ~= nil and payload.Id ~= nil then
			CheckoutSessionId = payload.Id
			CheckoutActiveRegister = payload.Register
			CheckoutSessionBypass = payload.Bypass == true
			CheckoutIsIdle = false
			CheckoutVisualMode = nil
			CheckoutIdleSince = nil
			CheckoutStopRequestedAt = 0
			CheckoutCycle = nil
			LastCheckoutAttemptSeq = 0
			if AutoCashier then
				CheckoutAutoManaged = true
			end
		end
	elseif action == "CheckoutVisual" then
		if payload.Id == CheckoutSessionId then
			CheckoutVisualMode = payload.Mode
			if payload.Mode == "Preparing" or payload.Mode == "Pickup" or payload.Mode == "Scan" then
				CheckoutIsIdle = false
				CheckoutIdleSince = nil
			end
		end
	elseif action == "Cycle" then
		if payload.Id == CheckoutSessionId then
			CheckoutIsIdle = false
			CheckoutIdleSince = nil
			CheckoutCycle = payload
		end
	elseif action == "Result" then
		if payload.Id == CheckoutSessionId then
			CheckoutCycle = nil
			CheckoutIsIdle = false
			CheckoutIdleSince = nil
			if payload.Hit == true then
				Stats.Checkout = Stats.Checkout + 1
				updateStatusUI("Scanning Checkout")
			end
		end
	elseif action == "Idle" then
		if payload.Id == CheckoutSessionId then
			CheckoutIsIdle = true
			CheckoutCycle = nil
			CheckoutIdleSince = os.clock()
		end
	elseif action == "CancelCycle" then
		if payload.Id == CheckoutSessionId then
			CheckoutCycle = nil
		end
	elseif action == "End" then
		if payload.Id == nil or payload.Id == CheckoutSessionId then
			CheckoutSessionId = nil
			CheckoutActiveRegister = nil
			CheckoutSessionBypass = false
			CheckoutIsIdle = false
			CheckoutVisualMode = nil
			CheckoutIdleSince = nil
			CheckoutStopRequestedAt = 0
			CheckoutAutoManaged = false
			CheckoutCycle = nil
			LastCheckoutAttemptSeq = 0
		end
	end
end

local function ensureCheckoutMinigameRemoteBound()
	if CheckoutMinigameRemote and CheckoutMinigameRemote.Parent then
		return CheckoutMinigameRemote
	end
	if not ReplicatedStorage then
		return nil
	end
	local ph = ReplicatedStorage:FindFirstChild("ProductHandler", true)
	local mg = ph and ph:FindFirstChild("Minigame")
	local remote = mg and mg:FindFirstChild("MinigameRemote")
	if remote and remote:IsA("RemoteEvent") then
		CheckoutMinigameRemote = remote
		trackConnection(remote.OnClientEvent:Connect(onCheckoutMinigameEvent))
		return remote
	end
	return nil
end

local function stepAutoCheckoutMinigame()
	if not Running or not AutoCashier or AutoFarmPaused or not CheckoutSessionId or CheckoutSessionBypass or not CheckoutCycle or not CheckoutMinigameRemote then
		return
	end

	local cycle = CheckoutCycle
	if LastCheckoutAttemptSeq == cycle.Sequence then
		return
	end

	local hitStart = tonumber(cycle.HitStart)
	local hitEnd = tonumber(cycle.HitEnd)
	if not hitStart or not hitEnd or hitEnd <= hitStart then
		return
	end

	local now = Workspace:GetServerTimeNow()
	local center = (hitStart + hitEnd) * 0.5
	if now >= center and now <= hitEnd then
		LastCheckoutAttemptSeq = cycle.Sequence
		pcall(function()
			CheckoutMinigameRemote:FireServer("Attempt", CheckoutSessionId, cycle.Sequence, now)
		end)
	end
end

ensureCheckoutMinigameRemoteBound()
if RunService and RunService.Heartbeat then
	trackConnection(RunService.Heartbeat:Connect(stepAutoCheckoutMinigame))
end

local function stopCheckoutSession(force)
	if not CheckoutSessionId then
		return false
	end
	local now = os.clock()
	if not force and (now - CheckoutStopRequestedAt) < 0.6 then
		return false
	end
	CheckoutStopRequestedAt = now

	local mainRemote = getMainRemote()
	if mainRemote and mainRemote.FireServer then
		pcall(function()
			mainRemote:FireServer("StopScanning", CheckoutSessionId)
		end)
		return true
	elseif CheckoutMinigameRemote and CheckoutMinigameRemote.FireServer then
		pcall(function()
			CheckoutMinigameRemote:FireServer("Stop", CheckoutSessionId)
		end)
		return true
	end
	return false
end

local function isValidWaitingItem(item, customersFolder)
	if not item or not item.Parent then
		return false
	end
	if item:GetAttribute("Abandoned") == true then
		return false
	end
	local cid = item:GetAttribute("CustomerId")
	if cid ~= nil then
		if not customersFolder then
			return false
		end
		local cust = customersFolder:FindFirstChild(tostring(cid))
		if not cust or cust:GetAttribute("Stealing") == true then
			return false
		end
	end
	return true
end

local function countPendingRegisterItems(reg)
	if not reg or not reg.Parent then
		return 0
	end
	local itemsFolder = reg:FindFirstChild("Items")
	if not itemsFolder then
		return 0
	end
	local misc = Workspace:FindFirstChild("Misc")
	local customersFolder = misc and misc:FindFirstChild("Customers")
	local count = 0
	for _, item in ipairs(itemsFolder:GetChildren()) do
		if isValidWaitingItem(item, customersFolder) then
			count = count + 1
		end
	end
	return count
end

local function isRealRegisterAvailable(reg, ignoreInUse)
	if not reg or not reg.Parent or not reg:IsDescendantOf(Workspace) then
		return false, nil, nil
	end
	if string.match(reg.Name, "^Checkout_") == nil then
		return false, nil, nil
	end
	if reg:GetAttribute("Broken") == true or reg:GetAttribute("PowerPowered") ~= true or reg:GetAttribute("PowerEnabled") ~= true then
		return false, nil, nil
	end
	if not ignoreInUse and reg:GetAttribute("InUse") == true then
		return false, nil, nil
	end
	local regRoot = reg:FindFirstChild("Root")
	local promptHolder = regRoot and regRoot:FindFirstChild("Prompt")
	local startPrompt = promptHolder and promptHolder:FindFirstChild("StartScanning")
	if not startPrompt or not startPrompt:IsA("ProximityPrompt") or not startPrompt.Enabled then
		return false, nil, nil
	end
	return true, startPrompt, regRoot
end

local function findRealCheckoutTarget(character, rootPart, excludeReg)
	if isCarryingTrash(character) then
		return nil, nil, nil
	end

	local tagged = getTaggedSafe("Checkout")
	if #tagged == 0 then
		return nil, nil, nil
	end

	local bestReg = nil
	local bestPrompt = nil
	local bestCF = nil
	local bestDist = math.huge

	for _, reg in ipairs(tagged) do
		if reg ~= excludeReg and countPendingRegisterItems(reg) > 0 then
			local ok, startPrompt, regRoot = isRealRegisterAvailable(reg, false)
			if ok then
				local pos = getPromptWorldPosition(startPrompt)
				if pos and rootPart then
					local dist = (pos - rootPart.Position).Magnitude
					local maxDist = math.max(12, (startPrompt.MaxActivationDistance or 7) + 3)
					if AutoTeleport or dist <= maxDist then
						if dist < bestDist then
							local workAtt = regRoot:FindFirstChild("WorkPosition")
							bestDist = dist
							bestReg = reg
							bestPrompt = startPrompt
							bestCF = getWorkCFrame(workAtt, pos)
						end
					end
				end
			end
		end
	end

	return bestReg, bestPrompt, bestCF
end

local function findStealingCustomer(rootPart)
	local misc = Workspace:FindFirstChild("Misc")
	local customers = misc and misc:FindFirstChild("Customers")
	if not customers then
		return nil, nil, math.huge
	end

	local now = os.clock()
	local bestThief = nil
	local bestRoot = nil
	local bestDist = math.huge

	for _, cust in ipairs(customers:GetChildren()) do
		if cust:IsA("Model") and cust:GetAttribute("Stealing") == true then
			local cd = ThiefCooldown[cust]
			if not cd or now >= cd then
				local thiefRoot = cust.PrimaryPart or cust:FindFirstChild("HumanoidRootPart")
				if thiefRoot and rootPart then
					local dist = (thiefRoot.Position - rootPart.Position).Magnitude
					if AutoTeleport or dist <= 12 then
						if dist < bestDist then
							bestDist = dist
							bestThief = cust
							bestRoot = thiefRoot
						end
					end
				end
			end
		end
	end

	return bestThief, bestRoot, bestDist
end

local function runStopThiefStep(character, rootPart)
	if isCarryingTrash(character) then
		return false
	end

	local thief, thiefRoot = findStealingCustomer(rootPart)
	if not thief or not thiefRoot then
		return false
	end

	updateStatusUI("Menangkap Pencuri (StopThief)")
	teleportIfAllowed(rootPart, CFrame.new(thiefRoot.Position + Vector3.new(0, 2, 0)), 6)
	if not isWithinDistance(rootPart, thiefRoot.Position, 12) then
		return false
	end

	local fired = false
	local thiefPrompt = thief:FindFirstChild("StopThief", true)
	if thiefPrompt and thiefPrompt:IsA("ProximityPrompt") and thiefPrompt.Enabled then
		fired = safeFirePrompt(thiefPrompt)
	else
		local mainRemote = getMainRemote()
		if mainRemote and mainRemote.FireServer then
			local ok = pcall(function()
				mainRemote:FireServer("StopThief", thief)
			end)
			fired = ok
		end
	end

	if fired then
		ThiefCooldown[thief] = os.clock() + 3
		Stats.Thief = Stats.Thief + 1
		updateStatusUI("Pencuri Tertangkap!")
		task.wait(0.2)
		return true
	end

	return false
end

local function needsBloxBull()
	if Workspace:GetAttribute("TutorialMode") == true then
		return false
	end
	if os.clock() < BloxBullCooldown then
		return false
	end
	local stamina = LocalPlayer and tonumber(LocalPlayer:GetAttribute("Stamina"))
	if stamina == nil or stamina > BloxBullMinStamina then
		return false
	end
	local dynamic = Workspace:FindFirstChild("Dynamic")
	local vendors = dynamic and dynamic:FindFirstChild("Vendors")
	if vendors then
		local avail = tonumber(vendors:GetAttribute("Available"))
		if avail ~= nil and avail <= 0 then
			return false
		end
	end
	return true
end

local function findBloxBullVendor(character, rootPart, ignoreTrash)
	if not ignoreTrash and isCarryingTrash(character) then
		return nil, nil, math.huge
	end

	local bestPrompt = nil
	local bestCF = nil
	local bestDist = math.huge

	for prompt, _ in pairs(TrackedPrompts) do
		if prompt and prompt.Parent and prompt.Enabled and prompt.Name == "BuyBloxBull" then
			local model = prompt:FindFirstAncestorOfClass("Model")
			if not model or model:GetAttribute("InUse") ~= true then
				local pos = getPromptWorldPosition(prompt)
				if pos and rootPart then
					local dist = (pos - rootPart.Position).Magnitude
					local maxDist = (prompt.MaxActivationDistance or 8) + 3
					if AutoTeleport or dist <= maxDist then
						if dist < bestDist then
							local mRoot = model and model:FindFirstChild("Root")
							local workAtt = mRoot and mRoot:FindFirstChild("WorkPosition")
							bestDist = dist
							bestPrompt = prompt
							bestCF = getWorkCFrame(workAtt, pos)
						end
					end
				end
			end
		end
	end

	return bestPrompt, bestCF, bestDist
end

hasUrgentBloxBull = function(character, rootPart)
	if not AutoBuyBloxBull or not needsBloxBull() then
		return false
	end
	return findBloxBullVendor(character, rootPart, true) ~= nil
end

local function runBloxBullStep(character, rootPart)
	if not AutoBuyBloxBull or not needsBloxBull() then
		return false
	end

	local prompt, workCF = findBloxBullVendor(character, rootPart)
	if not prompt or not workCF then
		return false
	end

	updateStatusUI("Minum BloxBull (Isi Stamina)")
	teleportIfAllowed(rootPart, workCF, 5)
	if safeFirePrompt(prompt) then
		BloxBullCooldown = os.clock() + 8
		task.wait(0.25)
		return true
	end

	return false
end

---------------------------------------
-- PAYCHECK / TIMEPAYOUT INTEGRATION
---------------------------------------
local function enqueuePaycheckToken(token)
	if type(token) ~= "string" or token == "" then
		return
	end
	if ClaimedPaycheckTokens[token] or QueuedPaycheckSet[token] then
		return
	end
	QueuedPaycheckSet[token] = true
	table.insert(PendingPaycheckTokens, token)
end

local function removePendingPaycheckToken(token)
	QueuedPaycheckSet[token] = nil
	for i = #PendingPaycheckTokens, 1, -1 do
		if PendingPaycheckTokens[i] == token then
			table.remove(PendingPaycheckTokens, i)
		end
	end
end

local function onPaycheckReceiptEvent(payload)
	if not Running or type(payload) ~= "table" then
		return
	end
	if payload.Reason == "Daily Wage" or payload.ClaimType ~= "Playtime" then
		return
	end
	if type(payload.Id) == "string" and payload.Id ~= "" then
		enqueuePaycheckToken(payload.Id)
	end
end

local function onTimePayoutEvent(action, payload)
	if not Running or action ~= "ClaimResult" or type(payload) ~= "table" then
		return
	end
	local token = payload.Token
	if type(token) ~= "string" or token == "" then
		return
	end

	if PaycheckClaimInFlight == token then
		PaycheckClaimInFlight = nil
		PaycheckClaimSentAt = 0
	end

	if payload.Ok == true then
		if not ClaimedPaycheckTokens[token] then
			ClaimedPaycheckTokens[token] = true
			removePendingPaycheckToken(token)
			Stats.Paycheck = Stats.Paycheck + 1
			PaycheckNextAttemptAt = os.clock() + 0.35
			updateStatusUI()
		end
	else
		PaycheckNextAttemptAt = os.clock() + 5
	end
end

local function ensurePaycheckRemotesBound()
	if ReplicatedStorage then
		if not TimePayoutRemote or not TimePayoutRemote.Parent then
			local tpMod = ReplicatedStorage:FindFirstChild("TimePayout")
			local tpEvent = tpMod and tpMod:FindFirstChild("Event")
			if tpEvent and tpEvent:IsA("RemoteEvent") then
				TimePayoutRemote = tpEvent
				trackConnection(tpEvent.OnClientEvent:Connect(onTimePayoutEvent))
			end
		end
		if not PaycheckReceiptRemote or not PaycheckReceiptRemote.Parent then
			local pcMod = ReplicatedStorage:FindFirstChild("Paycheck", true)
			local pcEvent = pcMod and pcMod:FindFirstChild("Event")
			if pcEvent and pcEvent:IsA("RemoteEvent") then
				PaycheckReceiptRemote = pcEvent
				trackConnection(pcEvent.OnClientEvent:Connect(onPaycheckReceiptEvent))
			end
		end
	end
	return TimePayoutRemote
end

ensurePaycheckRemotesBound()

local function stepAutoClaimPaycheck()
	if not Running or not AutoClaimPaycheck or AutoFarmPaused or isStationTransitioning() then
		return false
	end
	if LocalPlayer and LocalPlayer:GetAttribute("TimePayout_Eligible") == false then
		return false
	end

	ensurePaycheckRemotesBound()
	if not TimePayoutRemote or not TimePayoutRemote.FireServer then
		return false
	end

	local now = os.clock()
	if PaycheckClaimInFlight ~= nil and (now - PaycheckClaimSentAt) >= 10 then
		PaycheckClaimInFlight = nil
		PaycheckClaimSentAt = 0
	end
	if PaycheckClaimInFlight ~= nil or now < PaycheckNextAttemptAt then
		return false
	end

	if LocalPlayer and LocalPlayer:GetAttribute("TimePayout_Ready") == true then
		local attrToken = LocalPlayer:GetAttribute("TimePayout_Token")
		if type(attrToken) == "string" and attrToken ~= "" then
			enqueuePaycheckToken(attrToken)
		elseif (now - PaycheckLastSyncAt) >= 2.5 then
			PaycheckLastSyncAt = now
			pcall(function()
				TimePayoutRemote:FireServer("Sync")
			end)
			return false
		end
	end

	while #PendingPaycheckTokens > 0 do
		local token = PendingPaycheckTokens[1]
		if ClaimedPaycheckTokens[token] then
			removePendingPaycheckToken(token)
		else
			PaycheckClaimInFlight = token
			PaycheckClaimSentAt = now
			PaycheckNextAttemptAt = now + 0.35
			pcall(function()
				TimePayoutRemote:FireServer("Claim", token)
			end)
			return true
		end
	end

	return false
end

---------------------------------------
-- AUTO BUY STOCK, BUDGETING & SHIFT PROFIT
---------------------------------------
do
local SHOP_FALLBACK_CATALOG = {
	Tomato = { Category = "General", BuyPrice = 0.7, SellPrice = 1.65 },
	Potato = { Category = "General", BuyPrice = 0.77, SellPrice = 1.85 },
	Carrots = { Category = "General", BuyPrice = 0.8, SellPrice = 1.95 },
	Cucumber = { Category = "General", BuyPrice = 1.25, SellPrice = 3.2 },
	["Bubble Gum"] = { Category = "General", BuyPrice = 0.65, SellPrice = 1.35 },
	Donut = { Category = "General", BuyPrice = 0.7, SellPrice = 1.5 },
	["Candy Bar"] = { Category = "General", BuyPrice = 0.75, SellPrice = 1.5 },
	["Strawberry Snack"] = { Category = "General", BuyPrice = 0.8, SellPrice = 1.5 },
	["Generic Cookies"] = { Category = "General", BuyPrice = 1.0, SellPrice = 2.0 },
	Chips = { Category = "General", BuyPrice = 1.05, SellPrice = 2.4 },
	["Beef Jerky"] = { Category = "General", BuyPrice = 1.65, SellPrice = 4.2 },
	["Chocolate Bar"] = { Category = "General", BuyPrice = 1.8, SellPrice = 4.25 },
	Muffin = { Category = "General", BuyPrice = 1.4, SellPrice = 3.25 },
	Cake = { Category = "General", BuyPrice = 2.25, SellPrice = 5.7 },
	Water = { Category = "General", BuyPrice = 0.7, SellPrice = 1.75 },
	["Canned Soda"] = { Category = "General", BuyPrice = 0.9, SellPrice = 2.1 },
	Milk = { Category = "General", BuyPrice = 1.15, SellPrice = 2.75 },
	["Generic Soda"] = { Category = "General", BuyPrice = 1.25, SellPrice = 3.1 },
	BloxBull = { Category = "General", BuyPrice = 2.5, SellPrice = 5.4 },
	["Water Jug"] = { Category = "General", BuyPrice = 2.0, SellPrice = 4.5 },
	["Blox Elixir"] = { Category = "General", BuyPrice = 2.25, SellPrice = 6.0 },
	["Blox Elixir Jug"] = { Category = "General", BuyPrice = 2.75, SellPrice = 6.5 },
	["Bread Bun"] = { Category = "General", BuyPrice = 0.45, SellPrice = 1.2 },
	["Instant Noodles"] = { Category = "General", BuyPrice = 1.0, SellPrice = 2.5 },
	Cheese = { Category = "General", BuyPrice = 1.2, SellPrice = 2.95 },
	Hotdog = { Category = "General", BuyPrice = 1.4, SellPrice = 3.55 },
	["Pizza Slice"] = { Category = "General", BuyPrice = 1.85, SellPrice = 4.9 },
	Cereal = { Category = "General", BuyPrice = 1.5, SellPrice = 3.5 },
	["Minced Meat"] = { Category = "General", BuyPrice = 2.05, SellPrice = 5.2 },
	["Whole Bread"] = { Category = "General", BuyPrice = 1.8, SellPrice = 3.9 },
	Eggs = { Category = "General", BuyPrice = 2.0, SellPrice = 4.5 },
	Hamburger = { Category = "General", BuyPrice = 2.0, SellPrice = 5.0 },
	["Instant Meal"] = { Category = "General", BuyPrice = 2.25, SellPrice = 5.8 },
	Pizza = { Category = "General", BuyPrice = 2.5, SellPrice = 6.5 },
	["Ice Cream Cone"] = { Category = "General", BuyPrice = 1.25, SellPrice = 3.0 },
	["Homemade Fishfingers"] = { Category = "General", BuyPrice = 1.55, SellPrice = 4.1 },
	["Frozen Sausages"] = { Category = "General", BuyPrice = 1.9, SellPrice = 4.85 },
	["Frozen Veggies"] = { Category = "General", BuyPrice = 1.8, SellPrice = 4.45 },
	["Ice Cream"] = { Category = "General", BuyPrice = 2.3, SellPrice = 6.1 },
	["Windscreen Washer Fluid"] = { Category = "General", BuyPrice = 1.3, SellPrice = 3.15 },
	["Washing Powder"] = { Category = "General", BuyPrice = 1.8, SellPrice = 4.4 },
	["All Around Cleaner"] = { Category = "General", BuyPrice = 2.05, SellPrice = 4.95 },
	["Brake Fluid"] = { Category = "General", BuyPrice = 2.45, SellPrice = 6.2 },
	Lubricant = { Category = "General", BuyPrice = 2.2, SellPrice = 5.45 },
	["Motor Oil"] = { Category = "General", BuyPrice = 2.75, SellPrice = 6.4 },
	Gasoline87 = { Category = "Fuel", BuyPrice = 0.6, SellPrice = 1.2 },
	Gasoline90 = { Category = "Fuel", BuyPrice = 0.8, SellPrice = 1.65 },
	Gasoline94 = { Category = "Fuel", BuyPrice = 1.05, SellPrice = 2.3 },
	DieselBasic = { Category = "Fuel", BuyPrice = 0.9, SellPrice = 1.8 },
	DieselPlus = { Category = "Fuel", BuyPrice = 1.25, SellPrice = 2.6 },
	Electricity = { Category = "Fuel", BuyPrice = 0.18, SellPrice = 0.75, Hidden = true },
	["Door (Left)"] = { Category = "Garage", BuyPrice = 10.0, SellPrice = nil },
	["Door (Right)"] = { Category = "Garage", BuyPrice = 10.0, SellPrice = nil },
	["Mirror (Left)"] = { Category = "Garage", BuyPrice = 2.5, SellPrice = nil },
	["Mirror (Right)"] = { Category = "Garage", BuyPrice = 2.5, SellPrice = nil },
	Brakedisk = { Category = "Garage", BuyPrice = 2.3, SellPrice = nil },
	Wheel = { Category = "Garage", BuyPrice = 4.0, SellPrice = nil },
}

local function isFiniteNumber(n)
	return type(n) == "number" and n == n and math.abs(n) < math.huge
end

local function clampNumber(v, lo, hi)
	if v < lo then
		return lo
	elseif v > hi then
		return hi
	end
	return v
end

local function roundMoney(n)
	if not isFiniteNumber(n) then
		return 0
	end
	local v = math.floor(math.abs(n) * 100 + 0.5 + 1e-7) / 100
	if n < 0 then
		return -v
	end
	return v
end

local function formatMoney(n)
	local v = roundMoney(n)
	if v < 0 then
		return string.format("-$%.2f", math.abs(v))
	end
	return string.format("$%.2f", v)
end

local function formatClockString(clockHours)
	local hTotal = tonumber(clockHours) or 0
	if not isFiniteNumber(hTotal) then
		hTotal = 0
	end
	local wrapped = hTotal % 24
	local hh = math.floor(wrapped)
	local mm = math.floor((wrapped - hh) * 60)
	return string.format("%02d:%02d", hh, mm)
end

local function tryGetStatHolder()
	if ShopState.CachedStatHolder ~= false then
		return ShopState.CachedStatHolder
	end
	if type(require) ~= "function" or not ReplicatedStorage then
		ShopState.CachedStatHolder = nil
		return nil
	end
	local mod = ReplicatedStorage:FindFirstChild("StatHolder")
	if not mod then
		ShopState.CachedStatHolder = nil
		return nil
	end
	local ok, res = pcall(require, mod)
	if ok and type(res) == "table" and type(res.Shop) == "table" then
		ShopState.CachedStatHolder = res
		return res
	end
	ShopState.CachedStatHolder = nil
	return nil
end

local function tryGetGamemodeStats()
	if ShopState.CachedGamemodeStats ~= false then
		return ShopState.CachedGamemodeStats
	end
	if type(require) ~= "function" or not ReplicatedStorage then
		ShopState.CachedGamemodeStats = nil
		return nil
	end
	local mod = ReplicatedStorage:FindFirstChild("Gamemode_Stats")
	if not mod then
		ShopState.CachedGamemodeStats = nil
		return nil
	end
	local ok, res = pcall(require, mod)
	if ok and type(res) == "table" then
		ShopState.CachedGamemodeStats = res
		return res
	end
	ShopState.CachedGamemodeStats = nil
	return nil
end

local function getShopFunc()
	if ShopState.ShopFuncRemote and ShopState.ShopFuncRemote.Parent then
		return ShopState.ShopFuncRemote
	end
	if not ReplicatedStorage then
		return nil
	end
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local sf = remotes and remotes:FindFirstChild("ShopFunc")
	if sf and sf:IsA("RemoteFunction") then
		ShopState.ShopFuncRemote = sf
		return sf
	end
	return nil
end

local function getStationFolder()
	local dynamic = Workspace:FindFirstChild("Dynamic")
	if not dynamic then
		return nil
	end
	return dynamic:FindFirstChild("Station")
end

local function getShopEntry(productName)
	local sh = tryGetStatHolder()
	if sh and type(sh.Shop) == "table" and sh.Shop[productName] then
		return sh.Shop[productName]
	end
	return SHOP_FALLBACK_CATALOG[productName]
end

local function isProductHidden(productName, entry)
	if productName == "Electricity" then
		return true
	end
	if entry and entry.Hidden == true then
		return true
	end
	return false
end

local function isCategoryEnabled(category)
	if category == "General" then
		return ShopConfig.CatGeneral
	elseif category == "Fuel" then
		return ShopConfig.CatFuel
	elseif category == "Garage" then
		return ShopConfig.CatGarage
	end
	return false
end

local function getShopUnitBuyPrice(productName, discount, entry)
	local sh = tryGetStatHolder()
	if sh and type(sh.GetStockUnitPrice) == "function" then
		local ok, unitPrice = pcall(sh.GetStockUnitPrice, LocalPlayer, productName)
		if ok and isFiniteNumber(unitPrice) and unitPrice > 0 then
			return roundMoney(unitPrice)
		end
	end
	local basePrice = 0
	if entry then
		basePrice = tonumber(entry.BuyPrice) or tonumber(entry.Price) or 0
	end
	if basePrice <= 0 then
		return 0
	end
	local discFactor = 1 - clampNumber(tonumber(discount) or 0, -1, 0.95)
	return math.max(0.01, roundMoney(basePrice * discFactor))
end

local function getShopUnitSellPrice(productName, category, entry, saleAttr)
	if category == "Garage" then
		return 0
	end
	local sh = tryGetStatHolder()
	if sh then
		if category == "Fuel" and type(sh.GetFuelSellPrice) == "function" then
			local ok, p = pcall(sh.GetFuelSellPrice, productName)
			if ok and isFiniteNumber(p) and p >= 0 then
				return roundMoney(p)
			end
		elseif type(sh.GetProductSellPrice) == "function" then
			local ok, p = pcall(sh.GetProductSellPrice, productName)
			if ok and isFiniteNumber(p) and p >= 0 then
				return roundMoney(p)
			end
		end
	end
	local baseSell = entry and tonumber(entry.SellPrice) or 0
	if baseSell <= 0 then
		return 0
	end
	local sale = tonumber(saleAttr) or 0
	if not isFiniteNumber(sale) then
		sale = 0
	end
	return math.max(0, roundMoney(baseSell * (1 - clampNumber(sale, -1, 1))))
end

local function getShopOrderTotal(subtotal, quickDelivery)
	local sub = math.max(0, roundMoney(tonumber(subtotal) or 0))
	if sub <= 0 then
		return 0
	end
	local sh = tryGetStatHolder()
	if sh and type(sh.GetStockOrderTotal) == "function" then
		local ok, total = pcall(sh.GetStockOrderTotal, sub, quickDelivery == true)
		if ok and isFiniteNumber(total) and total >= 0 then
			return roundMoney(total)
		end
	end
	if quickDelivery == true then
		return roundMoney(sub * 1.25)
	end
	return sub
end

local function hasPurchaseStockPermission()
	local sh = tryGetStatHolder()
	if sh and type(sh.PlayerHasPermission) == "function" then
		local ok, allowed = pcall(sh.PlayerHasPermission, LocalPlayer, "PuchaseStock")
		if ok and type(allowed) == "boolean" then
			return allowed
		end
	end
	if LocalPlayer then
		local permAttr = LocalPlayer:GetAttribute("Permission_PuchaseStock")
		if type(permAttr) == "boolean" then
			return permAttr
		end
		if LocalPlayer:GetAttribute("Permission_ManagerAuthority") == true then
			return true
		end
	end
	return true
end

local function getStationSpendLimitSafe()
	local sh = tryGetStatHolder()
	if sh and type(sh.GetStationSpendLimit) == "function" then
		local ok, limit = pcall(sh.GetStationSpendLimit, LocalPlayer)
		if ok and isFiniteNumber(limit) and limit >= 0 then
			return roundMoney(limit)
		end
	end
	local station = getStationFolder()
	local stationMoney = 0
	if station then
		local rawMoney = tonumber(station:GetAttribute("Money"))
		if isFiniteNumber(rawMoney) and rawMoney > 0 then
			stationMoney = rawMoney
		end
	end
	local clockTime = tonumber(Workspace:GetAttribute("GameClockTime")) or 0
	if not isFiniteNumber(clockTime) then
		clockTime = 0
	end
	local nightReserve = 0
	if station and (clockTime % 24) >= 21 then
		local rawBills = tonumber(station:GetAttribute("EstBills"))
		if isFiniteNumber(rawBills) and rawBills > 0 then
			nightReserve = rawBills
		end
	end
	local availableFunds = math.max(0, stationMoney - nightReserve)
	local bypass = false
	if LocalPlayer then
		if LocalPlayer:GetAttribute("Permission_CommissionBypass") == true or LocalPlayer:GetAttribute("Permission_ManagerAuthority") == true then
			bypass = true
		end
	end
	if bypass then
		return roundMoney(availableFunds)
	end
	local contrib = LocalPlayer and LocalPlayer:GetAttribute("Contributions")
	if contrib == nil then
		return roundMoney(availableFunds)
	end
	local contribNum = tonumber(contrib)
	if not isFiniteNumber(contribNum) or contribNum < 0 then
		contribNum = 0
	end
	return roundMoney(math.min(contribNum, availableFunds))
end

local function canUseWalletForStock()
	local gm = tryGetGamemodeStats()
	if gm then
		local modeName = Workspace:GetAttribute("Gamemode")
		local modeCfg = (type(modeName) == "string" and gm[modeName]) or gm.Normal
		if type(modeCfg) == "table" and modeCfg.CanSpendWalletMoney ~= nil then
			return modeCfg.CanSpendWalletMoney == true
		end
	end
	return true
end

local function syncShiftTracker(stationMoney)
	local rawDay = tonumber(Workspace:GetAttribute("Day")) or tonumber(Workspace:GetAttribute("GameDay")) or 1
	if not isFiniteNumber(rawDay) or rawDay < 0 then
		rawDay = 1
	end
	local currentDay = math.floor(rawDay)
	if ShopState.ShiftDay == nil or currentDay ~= ShopState.ShiftDay then
		ShopState.ShiftDay = currentDay
		ShopState.ShiftStartMoney = roundMoney(stationMoney)
		ShopState.ShiftOrderCount = 0
		ShopState.ShiftOrderCost = 0
		ShopState.ShiftProjectedRevenue = 0
		ShopState.ShiftProjectedGrossProfit = 0
		ShopState.LastShiftRender = ""
	end
	if ShopState.ShiftStartMoney == nil then
		ShopState.ShiftStartMoney = roundMoney(stationMoney)
	end
end

local function computeFinancialSnapshot()
	local station = getStationFolder()
	local stationMoney = 0
	local estBills = 0
	if station then
		local m = tonumber(station:GetAttribute("Money"))
		if isFiniteNumber(m) and m > 0 then
			stationMoney = roundMoney(m)
		end
		local b = tonumber(station:GetAttribute("EstBills"))
		if isFiniteNumber(b) and b > 0 then
			estBills = roundMoney(b)
		end
	end

	syncShiftTracker(stationMoney)

	local billsReserve = roundMoney(estBills * (ShopConfig.BillsBufferPct / 100))
	local gameSpendLimit = getStationSpendLimitSafe()
	local stationAfterReserve = math.max(0, stationMoney - billsReserve - ShopConfig.ReserveMoney)
	local disposableStation = roundMoney(math.min(gameSpendLimit, stationAfterReserve))
	local cycleStation = roundMoney(disposableStation * (ShopConfig.MaxCyclePct / 100))

	local walletMoney = 0
	if LocalPlayer then
		local wm = tonumber(LocalPlayer:GetAttribute("Money"))
		if isFiniteNumber(wm) and wm > 0 then
			walletMoney = roundMoney(wm)
		end
	end
	local disposableWallet = roundMoney(math.max(0, walletMoney - ShopConfig.ReserveMoney))
	local cycleWallet = roundMoney(disposableWallet * (ShopConfig.MaxCyclePct / 100))

	local clockTime = tonumber(Workspace:GetAttribute("GameClockTime")) or 0
	if not isFiniteNumber(clockTime) then
		clockTime = 0
	end

	local statusKas = "AMAN"
	if stationMoney < billsReserve then
		statusKas = "DEFISIT BILLS"
	elseif disposableStation < 10 then
		statusKas = "TIPIS"
	end

	return {
		day = ShopState.ShiftDay or 1,
		clockTime = clockTime,
		stationMoney = stationMoney,
		estBills = estBills,
		billsReserve = billsReserve,
		gameSpendLimit = gameSpendLimit,
		disposableStation = disposableStation,
		cycleStation = cycleStation,
		walletMoney = walletMoney,
		disposableWallet = disposableWallet,
		cycleWallet = cycleWallet,
		statusKas = statusKas,
	}
end

local function updateShopStatusUI(text)
	if text then
		ShopState.LastOrderSummary = text
	end
	if ShopState.LastOrderSummary ~= ShopState.LastStatusRender then
		ShopState.LastStatusRender = ShopState.LastOrderSummary
		if ShopState.StatusParagraph and ShopState.StatusParagraph.Set then
			pcall(function()
				ShopState.StatusParagraph:Set({
					Title = "Status Auto Buy Stock",
					Content = ShopState.LastOrderSummary,
				})
			end)
		end
	end
end

local function updateShiftProfitUI(force)
	local snap = computeFinancialSnapshot()
	local startMoney = ShopState.ShiftStartMoney or snap.stationMoney
	local netKasChange = roundMoney(snap.stationMoney - startMoney)
	local kasPascaBills = roundMoney(snap.stationMoney - snap.estBills)
	local estNetShift = roundMoney(netKasChange + ShopState.ShiftProjectedRevenue - snap.estBills)
	local roiPct = 0
	if ShopState.ShiftOrderCost > 0 then
		roiPct = math.floor(((ShopState.ShiftProjectedGrossProfit / ShopState.ShiftOrderCost) * 100) + 0.5)
	end

	local rendered = string.format(
		"Hari ke-%d (%s) | Kas: %s\nSaldo Station: %s | Wallet: %s\nEst. Bills: %s (Buffer %d%%: %s)\nKas Bebas: %s | Limit Siklus (%d%%): %s\nOrder Shift: %dx (%s) -> Est. Omzet: %s\nEst. Laba Kotor Stok: %s (+%d%% ROI)\nKas Pasca-Bills: %s | Proyeksi Net Shift: %s",
		snap.day,
		formatClockString(snap.clockTime),
		snap.statusKas,
		formatMoney(snap.stationMoney),
		formatMoney(snap.walletMoney),
		formatMoney(snap.estBills),
		ShopConfig.BillsBufferPct,
		formatMoney(snap.billsReserve),
		formatMoney(snap.disposableStation),
		ShopConfig.MaxCyclePct,
		formatMoney(snap.cycleStation),
		ShopState.ShiftOrderCount,
		formatMoney(ShopState.ShiftOrderCost),
		formatMoney(ShopState.ShiftProjectedRevenue),
		formatMoney(ShopState.ShiftProjectedGrossProfit),
		roiPct,
		formatMoney(kasPascaBills),
		formatMoney(estNetShift)
	)

	if force or rendered ~= ShopState.LastShiftRender then
		ShopState.LastShiftRender = rendered
		if ShopState.ProfitParagraph and ShopState.ProfitParagraph.Set then
			pcall(function()
				ShopState.ProfitParagraph:Set({
					Title = "Proyeksi Profit & Bills (1 Shift)",
					Content = rendered,
				})
			end)
		end
	end
	return snap
end

local function buildShopOrderPlan(budgetLimit, quickDelivery)
	if not isFiniteNumber(budgetLimit) or budgetLimit <= 0.01 then
		return nil
	end
	if not ReplicatedStorage then
		return nil
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local products = assets and assets:FindFirstChild("Products")
	if not products then
		return nil
	end

	local wFuel = (ShopConfig.LowStockEnabled and ShopConfig.CatFuel) and math.max(0, ShopConfig.BudgetFuelPct) or 0
	local wGeneral = (ShopConfig.LowStockEnabled and ShopConfig.CatGeneral) and math.max(0, ShopConfig.BudgetGeneralPct) or 0
	local wGarage = (ShopConfig.LowStockEnabled and ShopConfig.CatGarage) and math.max(0, ShopConfig.BudgetGaragePct) or 0
	local wDiscount = ShopConfig.DiscountEnabled and math.max(0, ShopConfig.BudgetDiscountPct) or 0
	local totalW = wFuel + wGeneral + wGarage + wDiscount
	if totalW <= 0 then
		return nil
	end

	local capFuel = roundMoney(budgetLimit * (wFuel / totalW))
	local capGeneral = roundMoney(budgetLimit * (wGeneral / totalW))
	local capGarage = roundMoney(budgetLimit * (wGarage / totalW))
	local capDiscount = roundMoney(budgetLimit * (wDiscount / totalW))

	local fuelList = {}
	local generalList = {}
	local garageList = {}
	local discountList = {}

	local minDiscFrac = (ShopConfig.MinDiscountPct / 100) - 1e-6
	local lowThreshFrac = ShopConfig.LowStockPct / 100

	for _, prodObj in ipairs(products:GetChildren()) do
		local name = prodObj.Name
		local entry = getShopEntry(name)
		if not isProductHidden(name, entry) and prodObj:GetAttribute("Unlocked") == true then
			local category = prodObj:GetAttribute("Category") or (entry and entry.Category) or "General"
			if isCategoryEnabled(category) then
				local capacity = math.floor(tonumber(prodObj:GetAttribute("StorageCapacity")) or 0)
				if capacity > 0 then
					local stored = math.max(0, tonumber(prodObj:GetAttribute("StoredQuantity")) or 0)
					local incoming = math.max(0, tonumber(prodObj:GetAttribute("IncomingStock")) or 0)
					local effectiveStock = stored + incoming
					local maxBuy = math.max(0, math.floor(capacity - effectiveStock))

					if maxBuy > 0 then
						local discount = tonumber(prodObj:GetAttribute("Discount")) or 0
						if not isFiniteNumber(discount) then
							discount = 0
						end
						local isMarkup = (discount < -1e-6)
						local unitPrice = getShopUnitBuyPrice(name, discount, entry)

						if unitPrice > 0 then
							local sellPrice = getShopUnitSellPrice(name, category, entry, prodObj:GetAttribute("Sale"))
							local roi = 0
							if sellPrice > 0 and unitPrice > 0 then
								roi = (sellPrice - unitPrice) / unitPrice
							end

							local lowTarget
							local discTarget
							if category == "Fuel" then
								-- Fuel always aims for 100% full storage
								lowTarget = capacity
								discTarget = capacity
							else
								lowTarget = math.min(capacity, math.max(1, math.ceil(capacity * (ShopConfig.TargetFillLowPct / 100))))
								discTarget = math.min(capacity, math.max(1, math.ceil(capacity * (ShopConfig.TargetFillDiscountPct / 100))))
							end

							local lowThresholdUnits = math.floor((capacity * lowThreshFrac) + 1e-6)
							local allowWhenMarkup = (effectiveStock == 0)
							local lowTrigger = ShopConfig.LowStockEnabled and (effectiveStock <= lowThresholdUnits) and (not isMarkup or allowWhenMarkup)
							local discTrigger = ShopConfig.DiscountEnabled and (not isMarkup) and (discount >= minDiscFrac)

							local desiredLow = 0
							if lowTrigger then
								desiredLow = math.max(0, math.min(maxBuy, lowTarget - math.floor(effectiveStock)))
							end

							local desiredDisc = 0
							if discTrigger then
								desiredDisc = math.max(0, math.min(maxBuy, discTarget - math.floor(effectiveStock)))
							end

							if desiredLow > 0 or desiredDisc > 0 then
								local ratio = effectiveStock / capacity
								local cand = {
									name = name,
									category = category,
									unitPrice = unitPrice,
									sellPrice = sellPrice,
									roi = roi,
									discount = discount,
									effectiveStock = effectiveStock,
									ratio = ratio,
									maxBuy = maxBuy,
									desiredLow = desiredLow,
									desiredDisc = desiredDisc,
								}
								if desiredLow > 0 then
									if category == "Fuel" then
										table.insert(fuelList, cand)
									elseif category == "General" then
										table.insert(generalList, cand)
									elseif category == "Garage" then
										table.insert(garageList, cand)
									end
								end
								if desiredDisc > 0 then
									table.insert(discountList, cand)
								end
							end
						end
					end
				end
			end
		end
	end

	local function compareLow(a, b)
		local aEmpty = (a.effectiveStock == 0)
		local bEmpty = (b.effectiveStock == 0)
		if aEmpty ~= bEmpty then
			return aEmpty
		end
		if math.abs(a.ratio - b.ratio) > 1e-6 then
			return a.ratio < b.ratio
		end
		if math.abs(a.roi - b.roi) > 1e-6 then
			return a.roi > b.roi
		end
		return a.name < b.name
	end

	local function compareDiscount(a, b)
		if math.abs(a.discount - b.discount) > 1e-6 then
			return a.discount > b.discount
		end
		local aEmpty = (a.effectiveStock == 0)
		local bEmpty = (b.effectiveStock == 0)
		if aEmpty ~= bEmpty then
			return aEmpty
		end
		if math.abs(a.roi - b.roi) > 1e-6 then
			return a.roi > b.roi
		end
		return a.name < b.name
	end

	table.sort(fuelList, compareLow)
	table.sort(generalList, compareLow)
	table.sort(garageList, compareLow)
	table.sort(discountList, compareDiscount)

	local cart = {}
	local bought = {}
	local runningSubtotal = 0
	local currentOrderTotal = 0
	local projectedRevenue = 0

	local function packBucket(list, bucketCap, isDiscountPass)
		if bucketCap <= 0.01 or #list == 0 then
			return 0
		end
		local bucketSpent = 0
		for _, cand in ipairs(list) do
			local bucketLeft = bucketCap - bucketSpent
			local cycleLeft = budgetLimit - currentOrderTotal
			if bucketLeft <= 0.005 or cycleLeft <= 0.005 then
				break
			end
			local passCap = isDiscountPass and cand.desiredDisc or cand.desiredLow
			local already = bought[cand.name] or 0
			local room = math.min(cand.maxBuy, passCap) - already

			if room > 0 then
				local allowedLeft = math.min(bucketLeft, cycleLeft)
				local maxSub = roundMoney(cand.unitPrice * room)
				local fullNewTotal = getShopOrderTotal(runningSubtotal + maxSub, quickDelivery)
				local fullMarginal = roundMoney(fullNewTotal - currentOrderTotal)

				local bestQty = 0
				if fullMarginal <= allowedLeft + 1e-7 then
					bestQty = room
				else
					local lo = 1
					local hi = room
					while lo <= hi do
						local mid = math.floor((lo + hi) / 2)
						local sub = roundMoney(cand.unitPrice * mid)
						local newTot = getShopOrderTotal(runningSubtotal + sub, quickDelivery)
						local marginal = roundMoney(newTot - currentOrderTotal)
						if marginal <= allowedLeft + 1e-7 then
							bestQty = mid
							lo = mid + 1
						else
							hi = mid - 1
						end
					end
				end

				if bestQty > 0 then
					local addSub = roundMoney(cand.unitPrice * bestQty)
					local newTotal = getShopOrderTotal(runningSubtotal + addSub, quickDelivery)
					local marginal = roundMoney(newTotal - currentOrderTotal)
					runningSubtotal = roundMoney(runningSubtotal + addSub)
					currentOrderTotal = newTotal
					bucketSpent = roundMoney(bucketSpent + marginal)
					bought[cand.name] = already + bestQty
					cart[cand.name] = bought[cand.name]
					projectedRevenue = roundMoney(projectedRevenue + (cand.sellPrice * bestQty))
				end
			end
		end
		return bucketSpent
	end

	-- Pass 1: Dedicated bucket caps (Discount strictly bounded to capDiscount)
	packBucket(fuelList, capFuel, false)
	packBucket(generalList, capGeneral, false)
	packBucket(garageList, capGarage, false)
	packBucket(discountList, capDiscount, true)

	-- Pass 2: Selective rollover of unused cycle budget to non-discount categories ONLY
	local remainingCycle = roundMoney(math.max(0, budgetLimit - currentOrderTotal))
	if remainingCycle > 0.01 then
		packBucket(fuelList, remainingCycle, false)
		remainingCycle = roundMoney(math.max(0, budgetLimit - currentOrderTotal))
	end
	if remainingCycle > 0.01 then
		packBucket(generalList, remainingCycle, false)
		remainingCycle = roundMoney(math.max(0, budgetLimit - currentOrderTotal))
	end
	if remainingCycle > 0.01 then
		packBucket(garageList, remainingCycle, false)
	end

	local itemCount = 0
	local previewParts = {}
	for prodName, qty in pairs(cart) do
		itemCount = itemCount + 1
		if #previewParts < 4 then
			table.insert(previewParts, string.format("%s x%d", prodName, qty))
		end
	end
	if itemCount == 0 then
		return nil
	end
	table.sort(previewParts)
	local summary = table.concat(previewParts, ", ")
	if itemCount > 4 then
		summary = summary .. string.format(" (+%d lainnya)", itemCount - 4)
	end

	return {
		cart = cart,
		totalCost = currentOrderTotal,
		projectedRevenue = projectedRevenue,
		itemCount = itemCount,
		summary = summary,
	}
end

local function stepAutoBuyStock(forceNow)
	if not Running then
		return false
	end

	local snap = updateShiftProfitUI(false)

	if AutoFarmPaused or isStationTransitioning() then
		return false
	end
	if Workspace:GetAttribute("TutorialMode") == true then
		if forceNow then
			updateShopStatusUI("TutorialMode aktif: Auto Buy Stock dilewati.")
		end
		return false
	end
	if not ShopConfig.LowStockEnabled and not ShopConfig.DiscountEnabled then
		return false
	end

	local now = os.clock()
	if ShopState.OrderInFlight and (now - ShopState.OrderStartedAt) >= 15.0 then
		ShopState.OrderInFlight = false
		ShopState.OrderStartedAt = 0
	end
	if not forceNow and (ShopState.OrderInFlight or now < ShopState.OrderNextAttemptAt) then
		return false
	end

	local shopFunc = getShopFunc()
	if not shopFunc then
		if forceNow then
			updateShopStatusUI("Remote ShopFunc tidak ditemukan.")
		end
		return false
	end

	local plan = nil
	local useWallet = false
	local paymentLabel = "Station"

	if ShopConfig.PaymentMode == "Station Only" or ShopConfig.PaymentMode == "Auto (Station -> Wallet)" then
		if hasPurchaseStockPermission() and snap.cycleStation > 0.01 then
			plan = buildShopOrderPlan(snap.cycleStation, ShopConfig.QuickDelivery)
		end
	end

	if not plan and (ShopConfig.PaymentMode == "Wallet Only" or ShopConfig.PaymentMode == "Auto (Station -> Wallet)") then
		if canUseWalletForStock() and snap.cycleWallet > 0.01 then
			local walletPlan = buildShopOrderPlan(snap.cycleWallet, ShopConfig.QuickDelivery)
			if walletPlan then
				plan = walletPlan
				useWallet = true
				paymentLabel = "Wallet"
			end
		end
	end

	if not plan then
		ShopState.OrderNextAttemptAt = now + 4.0
		if forceNow then
			updateShopStatusUI("Tidak ada stok perlu dibeli / budget belum mencukupi.")
		end
		return false
	end

	local quickFlag = (ShopConfig.QuickDelivery == true)
	local walletArg = nil
	if useWallet then
		walletArg = true
	end

	ShopState.OrderInFlight = true
	ShopState.OrderStartedAt = now
	updateShopStatusUI(string.format("Mengirim order (%s | %s): %s", paymentLabel, formatMoney(plan.totalCost), plan.summary))

	task.spawn(function()
		local ok, res = pcall(shopFunc.InvokeServer, shopFunc, "SendOrder", { plan.cart, quickFlag, walletArg })
		ShopState.OrderInFlight = false
		ShopState.OrderStartedAt = 0
		local doneAt = os.clock()
		if ok and res then
			Stats.Orders = Stats.Orders + 1
			ShopState.ShiftOrderCount = ShopState.ShiftOrderCount + 1
			ShopState.ShiftOrderCost = roundMoney(ShopState.ShiftOrderCost + plan.totalCost)
			ShopState.ShiftProjectedRevenue = roundMoney(ShopState.ShiftProjectedRevenue + plan.projectedRevenue)
			ShopState.ShiftProjectedGrossProfit = roundMoney(ShopState.ShiftProjectedRevenue - ShopState.ShiftOrderCost)
			ShopState.OrderNextAttemptAt = doneAt + 4.0
			updateShopStatusUI(string.format("Order #%d Sukses (%s | %s): %s", Stats.Orders, paymentLabel, formatMoney(plan.totalCost), plan.summary))
			updateShiftProfitUI(true)
			updateStatusUI()
		else
			ShopState.OrderNextAttemptAt = doneAt + 8.0
			updateShopStatusUI(string.format("Order gagal/ditolak (%s) - retry 8s", paymentLabel))
		end
	end)

	return true
end

ShopController.updateShiftProfitUI = updateShiftProfitUI
ShopController.stepAutoBuyStock = stepAutoBuyStock
end

---------------------------------------
-- ESP / HIGHLIGHT MANAGER (<= 25)
---------------------------------------
local function clearHighlights()
	for adornee, hl in pairs(ActiveHighlights) do
		pcall(function()
			if hl and hl.Destroy then
				hl:Destroy()
			end
		end)
		ActiveHighlights[adornee] = nil
	end
end

local function refreshHighlights()
	if not Running or not EspEnabled then
		clearHighlights()
		return
	end

	local character, _, rootPart = getCharacterParts()
	local origin = rootPart and rootPart.Position or nil

	local candidates = {}
	local seenAdornee = {}

	local function addCandidate(adornee, category, worldPos)
		if not adornee or not adornee.Parent or seenAdornee[adornee] then
			return
		end
		seenAdornee[adornee] = true
		local dist = 0
		if origin and worldPos then
			dist = (worldPos - origin).Magnitude
		end
		table.insert(candidates, {
			adornee = adornee,
			category = category,
			dist = dist,
		})
	end

	-- 1. Checkout ESP (Green)
	if EspCategories.checkout then
		for _, reg in ipairs(getTaggedSafe("Checkout")) do
			if reg and reg.Parent and reg:IsDescendantOf(Workspace) and reg:GetAttribute("Broken") ~= true and countPendingRegisterItems(reg) > 0 then
				local pos = nil
				pcall(function()
					pos = reg:GetPivot().Position
				end)
				addCandidate(reg, "checkout", pos)
			end
		end
	end

	-- 2. Pump & Repair ESP (Orange)
	if EspCategories.pump then
		for _, car in ipairs(getTaggedSafe("RefuelingCar")) do
			if car and car.Parent and car:IsDescendantOf(Workspace) then
				local lid = car:FindFirstChild("Lid")
				local pFinish = lid and lid:FindFirstChild("FinishFuel")
				local pRefuel = lid and lid:FindFirstChild("Refuel")
				local p = nil
				if pFinish and pFinish:IsA("ProximityPrompt") and pFinish.Enabled then
					p = pFinish
				elseif pRefuel and pRefuel:IsA("ProximityPrompt") and pRefuel.Enabled then
					p = pRefuel
				end
				if p then
					addCandidate(car, "pump", getPromptWorldPosition(p))
				end
			end
		end
		for _, pump in ipairs(getTaggedSafe("FuelPump")) do
			if pump and pump.Parent and pump:IsDescendantOf(Workspace) and pump:GetAttribute("Broken") == true then
				local p = pump:FindFirstChild("RepairPump", true)
				if p and p:IsA("ProximityPrompt") and p.Enabled then
					addCandidate(pump, "pump", getPromptWorldPosition(p))
				end
			end
		end
	end

	-- 3. Clean, TrashBin, Dumpster & Windshield ESP (Red)
	if EspCategories.clean then
		for prompt, _ in pairs(TrackedPrompts) do
			if isCleanPromptValid(prompt) then
				addCandidate(getPromptAdornee(prompt), "clean", getPromptWorldPosition(prompt))
			end
		end
		for _, bin in ipairs(getTaggedSafe("TrashBin")) do
			if bin and bin.Parent and bin:IsDescendantOf(Workspace) then
				local stateVal = tonumber(bin:GetAttribute("State")) or 0
				local binRoot = bin:FindFirstChild("Root")
				local p = binRoot and binRoot:FindFirstChild("EmptyTrashbin")
				if not bin:GetAttribute("IsEmptying") and stateVal >= 0.2 and p and p:IsA("ProximityPrompt") and p.Enabled then
					addCandidate(bin, "clean", getPromptWorldPosition(p))
				end
			end
		end
		if isCarryingTrash(character) then
			for _, dumpster in ipairs(getTaggedSafe("Dumpster")) do
				if dumpster and dumpster.Parent and dumpster:IsDescendantOf(Workspace) and not dumpster:GetAttribute("InUse") then
					local p = dumpster:FindFirstChild("ThrowTrashbag", true)
					if p and p:IsA("ProximityPrompt") and p.Enabled then
						addCandidate(dumpster, "clean", getPromptWorldPosition(p))
					end
				end
			end
		end
		for _, car in ipairs(getTaggedSafe("RefuelingCar")) do
			if car and car.Parent and car:IsDescendantOf(Workspace) and not car:GetAttribute("WindshieldWashed") then
				local washWin = car:FindFirstChild("WashWindow", true)
				local p = washWin and washWin:FindFirstChild("CleanWindshield")
				if p and p:IsA("ProximityPrompt") and p.Enabled then
					addCandidate(car, "clean", getPromptWorldPosition(p))
				end
			end
		end
		local misc = Workspace:FindFirstChild("Misc")
		local customers = misc and misc:FindFirstChild("Customers")
		if customers then
			for _, cust in ipairs(customers:GetChildren()) do
				if cust:IsA("Model") and cust:GetAttribute("Stealing") == true then
					local tRoot = cust.PrimaryPart or cust:FindFirstChild("HumanoidRootPart")
					addCandidate(cust, "clean", tRoot and tRoot.Position or nil)
				end
			end
		end
	end

	-- 4. Restock Shelf & Box ESP (Blue)
	if EspCategories.restock then
		local neededProducts = {}
		local shelves = getTaggedSafe("Shelf")
		for _, shelf in ipairs(shelves) do
			if shelf and shelf.Parent and shelf:IsDescendantOf(Workspace) and shelf:GetAttribute("Category") ~= "Garage" then
				for _, child in ipairs(shelf:GetChildren()) do
					if child:IsA("BasePart") and string.match(child.Name, "^Valid_") then
						local prod = child:GetAttribute("CurrentProduct")
						local amt = tonumber(child:GetAttribute("Amount")) or 0
						local maxCap = tonumber(child:GetAttribute("Max")) or 0
						if type(prod) == "string" and prod ~= "" and maxCap > 0 and amt < maxCap then
							neededProducts[prod] = true
							addCandidate(child, "restock", child.Position)
						end
					end
				end
			end
		end
		for _, tagName in ipairs({ "StorageBox", "DeliveryBox" }) do
			for _, box in ipairs(getTaggedSafe(tagName)) do
				if box and box.Parent and box:IsDescendantOf(Workspace) and box:GetAttribute("DisplayOnly") ~= true then
					local content = box:GetAttribute("Content")
					if neededProducts[content] and (tonumber(box:GetAttribute("Amount")) or 0) > 0 then
						local pos = nil
						pcall(function()
							pos = box:GetPivot().Position
						end)
						addCandidate(box, "restock", pos)
					end
				end
			end
		end
	end

	table.sort(candidates, function(a, b)
		return a.dist < b.dist
	end)

	local desired = {}
	local limit = math.min(#candidates, MAX_HIGHLIGHTS)
	for i = 1, limit do
		local entry = candidates[i]
		desired[entry.adornee] = entry.category
	end

	for adornee, hl in pairs(ActiveHighlights) do
		if not desired[adornee] or not adornee.Parent or not hl or not hl.Parent then
			pcall(function()
				if hl and hl.Destroy then
					hl:Destroy()
				end
			end)
			ActiveHighlights[adornee] = nil
		end
	end

	for adornee, category in pairs(desired) do
		local color = ESP_COLORS[category]
		local existing = ActiveHighlights[adornee]
		if existing and existing.Parent then
			if existing.FillColor ~= color then
				existing.FillColor = color
				existing.Name = "ZachESP_" .. category
			end
		else
			local ok, hl = pcall(function()
				local h = Instance.new("Highlight")
				h.Name = "ZachESP_" .. category
				h.FillColor = color
				h.OutlineColor = Color3.fromRGB(255, 255, 255)
				h.FillTransparency = 0.65
				h.OutlineTransparency = 0.1
				h.Adornee = adornee
				h.Parent = adornee
				return h
			end)
			if ok and hl then
				ActiveHighlights[adornee] = hl
			end
		end
	end
end

---------------------------------------
-- CHECKOUT STEP (REAL PRODUCTHANDLER ONLY)
---------------------------------------
local function runCheckoutStep(character, rootPart)
	if not AutoCashier or isCarryingTrash(character) or CheckoutSessionId ~= nil then
		return false
	end
	if os.clock() < CheckoutStartCooldown then
		return false
	end

	local realReg, startPrompt, workCF = findRealCheckoutTarget(character, rootPart, nil)
	if not realReg or not startPrompt or not workCF then
		return false
	end

	updateStatusUI("Menuju Kasir (" .. realReg.Name .. ")")
	teleportIfAllowed(rootPart, workCF, 5)

	if not Running or not AutoCashier or AutoFarmPaused or CheckoutSessionId ~= nil then
		return false
	end
	if countPendingRegisterItems(realReg) <= 0 then
		return false
	end
	local stillReady, freshPrompt = isRealRegisterAvailable(realReg, false)
	if not stillReady or not freshPrompt then
		return false
	end

	if safeFirePrompt(freshPrompt) then
		CheckoutStartCooldown = os.clock() + 1.0
		CheckoutAutoManaged = true
		CheckoutIdleSince = nil
		CheckoutStopRequestedAt = 0
		updateStatusUI("Memulai Scan (" .. realReg.Name .. ")")
		task.wait(0.25)
		return true
	end

	return false
end

---------------------------------------
-- UNIFIED PRIORITY SCHEDULER & ESP LOOPS
---------------------------------------
task.spawn(function()
	while Running do
		if AutoFarmPaused then
			if CheckoutSessionId ~= nil and CheckoutAutoManaged then
				stopCheckoutSession(false)
			end
			if RestockSessionId ~= nil and RestockAutoManaged then
				stopRestockSession(false)
			end
			updateStatusUI("PAUSED (Tekan G untuk lanjut)")
			task.wait(0.2)
		elseif isStationTransitioning() then
			updateStatusUI("Menunggu transisi stasiun...")
			task.wait(0.3)
		else
			local character, humanoid, rootPart = getCharacterParts()
			if not character or not humanoid or not rootPart then
				updateStatusUI("Menunggu karakter...")
				task.wait(0.25)
			elseif humanoid.Sit then
				updateStatusUI("Sedang duduk (berdiri untuk lanjut)")
				task.wait(0.25)
			else
				if not CrankRemote then
					ensureCrankRemoteBound()
				end
				if not CheckoutMinigameRemote then
					ensureCheckoutMinigameRemoteBound()
				end
				if not RestockMinigameRemote then
					ensureRestockMinigameRemoteBound()
				end
				if not TimePayoutRemote or not PaycheckReceiptRemote then
					ensurePaycheckRemotesBound()
				end
				if AutoClaimPaycheck then
					stepAutoClaimPaycheck()
				end
				ShopController.stepAutoBuyStock(false)

				local urgentBloxBull = hasUrgentBloxBull(character, rootPart)

				-- Interrupt active sessions or run normal Checkout exit logic
				local checkoutExitStatusShown = false
				if urgentBloxBull then
					if CheckoutSessionId ~= nil then
						stopCheckoutSession(false)
						updateStatusUI("Stamina Rendah -> Keluar Kasir untuk BloxBull")
						checkoutExitStatusShown = true
					end
					if CrankSessionId ~= nil then
						stopCrankSession(false)
						updateStatusUI("Stamina Rendah -> Stop Crank untuk BloxBull")
						checkoutExitStatusShown = true
					end
					if RestockSessionId ~= nil then
						stopRestockSession(false)
						updateStatusUI("Stamina Rendah -> Stop Restock untuk BloxBull")
						checkoutExitStatusShown = true
					end
				elseif CheckoutSessionId ~= nil then
					if not AutoCashier then
						if CheckoutAutoManaged then
							stopCheckoutSession(false)
							updateStatusUI("Auto Cashier Dimatikan -> Keluar Kasir")
							checkoutExitStatusShown = true
						end
					else
						CheckoutAutoManaged = true
						local regBrokenOrDead = (CheckoutActiveRegister ~= nil) and (
							not CheckoutActiveRegister.Parent
							or CheckoutActiveRegister:GetAttribute("Broken") == true
							or CheckoutActiveRegister:GetAttribute("PowerPowered") ~= true
							or CheckoutActiveRegister:GetAttribute("PowerEnabled") ~= true
						)
						local curItems = CheckoutActiveRegister and countPendingRegisterItems(CheckoutActiveRegister) or 0
						local isVisualBusy = (
							CheckoutVisualMode == "Preparing"
							or CheckoutVisualMode == "Pickup"
							or CheckoutVisualMode == "Scan"
						)

						if regBrokenOrDead then
							stopCheckoutSession(false)
							updateStatusUI("Kasir Tidak Aktif -> Keluar Mode Kasir")
							checkoutExitStatusShown = true
						elseif curItems > 0 or CheckoutCycle ~= nil or isVisualBusy then
							CheckoutIsIdle = false
							CheckoutIdleSince = nil
						elseif CheckoutIsIdle then
							if CheckoutIdleSince == nil then
								CheckoutIdleSince = os.clock()
							end
							local elapsed = os.clock() - CheckoutIdleSince
							if elapsed >= CheckoutIdleExitDelay then
								stopCheckoutSession(false)
								updateStatusUI("Kasir Kosong -> Keluar Mode Kasir")
								checkoutExitStatusShown = true
							else
								local remaining = math.max(0, CheckoutIdleExitDelay - elapsed)
								updateStatusUI(string.format("Menunggu Antrean Kasir (%.1fs)", remaining))
								checkoutExitStatusShown = true
							end
						end
					end
				end

				local busy, busyReason = isPlayerBusy(rootPart)
				if busy then
					if not checkoutExitStatusShown then
						updateStatusUI("Menunggu tugas selesai (" .. tostring(busyReason) .. ")")
					end
					task.wait(0.2)
				else
					local didWork = false

					-- Priority 0 (URGENT): Drink BloxBull immediately when stamina <= threshold
					if urgentBloxBull then
						if isCarryingTrash(character) then
							local dumpPrompt, dumpCF = findDumpsterTarget(rootPart)
							if dumpPrompt and dumpCF then
								updateStatusUI("Stamina Rendah -> Buang Sampah dulu untuk BloxBull")
								teleportIfAllowed(rootPart, dumpCF, 5)
								if safeFirePrompt(dumpPrompt) then
									Stats.Clean = Stats.Clean + 1
									task.wait(0.25)
									didWork = true
								end
							end
						else
							didWork = runBloxBullStep(character, rootPart)
						end
					end

					-- Priority 0.25: Hand-Free Guard (dispose trash before other tasks)
					if not didWork and AutoClean and isCarryingTrash(character) then
						local trashAmt = tonumber(character:GetAttribute("CarryingTrash_Amount")) or 1
						if trashAmt >= 2 or not findTrashBinTarget(character, rootPart) then
							didWork = runDisposeTrashStep(character, rootPart)
						end
					end

					-- Priority 0.5: Catch stealing customers
					if not didWork and AutoStopThief then
						didWork = runStopThiefStep(character, rootPart)
					end

					-- Priority 1: Checkout (only when customer is waiting)
					if not didWork and AutoCashier then
						didWork = runCheckoutStep(character, rootPart)
					end

					-- Priority 2: FuelHandler (FinishFuel -> Refuel -> RepairPump -> WashWindshield)
					if not didWork and AutoPump then
						didWork = runPumpStep(character, rootPart)
					end
					if not didWork and AutoRepairPump then
						didWork = runRepairPumpStep(character, rootPart)
					end
					if not didWork and AutoWashWindshield then
						didWork = runWindshieldStep(character, rootPart)
					end

					-- Priority 3: JanitorHandler (Clean / TrashBin / Dumpster)
					if not didWork and AutoClean then
						didWork = runJanitorStep(character, rootPart)
					end

					-- Priority 4: DeliveryAndHandling (2-Step Restock)
					if not didWork and AutoRestock then
						didWork = runRestockStep(character, rootPart)
					end

					-- Priority 5: Auto Start Crank Generator
					if not didWork and AutoStartCrank then
						didWork = runAutoStartCrankStep(character, rootPart)
					end

					-- Free Standby (no forced teleport to kasir)
					if not didWork then
						updateStatusUI("Idle / Standby")
						task.wait(0.15)
					end
				end
			end
		end
	end
end)

task.spawn(function()
	while Running do
		if EspEnabled then
			refreshHighlights()
		end
		task.wait(0.5)
	end
end)

---------------------------------------
-- CHARACTER & ANTI-AFK CONNECTIONS
---------------------------------------
trackConnection(LocalPlayer.CharacterAdded:Connect(function(character)
	if not Running then
		return
	end
	local humanoid = character:WaitForChild("Humanoid", 5)
	if humanoid then
		humanoid.WalkSpeed = CurrentWalkSpeed
	end
end))

trackConnection(LocalPlayer.Idled:Connect(function()
	if Running and AntiAfkEnabled then
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end
end))

---------------------------------------
-- DEBUG PROMPT SCANNER
---------------------------------------
local function runDebugPromptScan()
	local counts = {
		checkout = 0,
		pump = 0,
		clean = 0,
		restock = 0,
		unmatched = 0,
	}
	local total = 0
	local enabledCount = 0
	local reportLines = {}
	local unmatchedSamples = {}

	local rootPart = getCharacterRootPart()
	local origin = rootPart and rootPart.Position or nil

	for prompt, _ in pairs(TrackedPrompts) do
		if prompt and prompt.Parent then
			total = total + 1
			if prompt.Enabled then
				enabledCount = enabledCount + 1
			end

			local tag
			if isInsidePlayerCharacter(prompt) then
				tag = "player"
			else
				tag = classifyPrompt(prompt) or "unmatched"
			end

			if counts[tag] ~= nil then
				counts[tag] = counts[tag] + 1
			end

			local distStr = "?"
			local pos = getPromptWorldPosition(prompt)
			if origin and pos then
				distStr = string.format("%.1f", (pos - origin).Magnitude)
			end

			local fullName = prompt.Name
			pcall(function()
				fullName = prompt:GetFullName()
			end)

			local line = string.format(
				"[%s] Enabled=%s | Dist=%s | MaxDist=%s | Action=%q | Object=%q | Path=%s",
				string.upper(tag),
				tostring(prompt.Enabled),
				distStr,
				tostring(prompt.MaxActivationDistance),
				tostring(prompt.ActionText or ""),
				tostring(prompt.ObjectText or ""),
				tostring(fullName)
			)
			table.insert(reportLines, line)
			print(line)

			if tag == "unmatched" and prompt.Enabled and #unmatchedSamples < 5 then
				table.insert(
					unmatchedSamples,
					string.format("- %s (Action: %q, Object: %q)", tostring(prompt.Parent.Name), tostring(prompt.ActionText or ""), tostring(prompt.ObjectText or ""))
				)
			end
		end
	end

	local summary = string.format(
		"Total: %d (Aktif: %d)\nCheckout: %d | Pump: %d | Clean: %d | Restock: %d | Unmatched: %d",
		total,
		enabledCount,
		counts.checkout,
		counts.pump,
		counts.clean,
		counts.restock,
		counts.unmatched
	)
	if #unmatchedSamples > 0 then
		summary = summary .. "\n\nContoh Unmatched Aktif:\n" .. table.concat(unmatchedSamples, "\n")
	end

	if DebugResultParagraph and DebugResultParagraph.Set then
		pcall(function()
			DebugResultParagraph:Set({
				Title = "Hasil Scan Terakhir",
				Content = summary,
			})
		end)
	end

	local copied = false
	if type(setclipboard) == "function" then
		copied = pcall(setclipboard, summary .. "\n\n--- DETAIL ---\n" .. table.concat(reportLines, "\n"))
	end

	if Rayfield and Rayfield.Notify then
		Rayfield:Notify({
			Title = "Prompt Scanner",
			Content = string.format("Ditemukan %d prompt (%d aktif).%s", total, enabledCount, copied and " Disalin ke clipboard." or " Cek console F9."),
			Duration = 4,
		})
	end
end

---------------------------------------
-- FULL CLEANUP (DELETE GUI)
---------------------------------------
local function fullCleanup()
	if CheckoutSessionId ~= nil and CheckoutAutoManaged then
		stopCheckoutSession(true)
	end
	if RestockSessionId ~= nil and RestockAutoManaged then
		stopRestockSession(true)
	end
	Running = false
	AutoCashier = false
	AutoPump = false
	AutoRepairPump = false
	AutoWashWindshield = false
	AutoClean = false
	AutoRestock = false
	AutoCrankMinigame = false
	AutoStartCrank = false
	AutoStopThief = false
	AutoBuyBloxBull = false
	AutoClaimPaycheck = false
	ShopConfig.LowStockEnabled = false
	ShopConfig.DiscountEnabled = false
	ShopState.ShopFuncRemote = nil
	ShopState.OrderInFlight = false
	ShopState.OrderStartedAt = 0
	ShopState.OrderNextAttemptAt = 0
	ShopState.LastOrderSummary = "Belum ada order otomatis."
	ShopState.LastStatusRender = ""
	ShopState.LastShiftRender = ""
	ShopState.ShiftDay = nil
	ShopState.ShiftStartMoney = nil
	ShopState.ShiftOrderCount = 0
	ShopState.ShiftOrderCost = 0
	ShopState.ShiftProjectedRevenue = 0
	ShopState.ShiftProjectedGrossProfit = 0
	CrankSessionId = nil
	CrankCyclePacket = nil
	LastCrankTappedCycle = 0
	CrankStopRequestedAt = 0
	CrankRemote = nil
	CheckoutSessionId = nil
	CheckoutActiveRegister = nil
	CheckoutSessionBypass = false
	CheckoutIsIdle = false
	CheckoutVisualMode = nil
	CheckoutIdleSince = nil
	CheckoutStopRequestedAt = 0
	CheckoutStartCooldown = 0
	CheckoutAutoManaged = false
	CheckoutCycle = nil
	LastCheckoutAttemptSeq = 0
	CheckoutMinigameRemote = nil
	resetRestockSessionState()
	RestockMinigameRemote = nil
	TimePayoutRemote = nil
	PaycheckReceiptRemote = nil
	PendingPaycheckTokens = {}
	QueuedPaycheckSet = {}
	ClaimedPaycheckTokens = {}
	PaycheckClaimInFlight = nil
	PaycheckClaimSentAt = 0
	PaycheckNextAttemptAt = 0
	PaycheckLastSyncAt = 0
	ThiefCooldown = {}
	EspEnabled = false
	AutoFarmPaused = false
	WindshieldAttemptCooldown = {}

	for _, conn in ipairs(Connections) do
		pcall(function()
			if conn and conn.Disconnect then
				conn:Disconnect()
			end
		end)
	end
	Connections = {}

	restoreAllPrompts()
	clearHighlights()

	local character = LocalPlayer and LocalPlayer.Character
	if character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			pcall(function()
				humanoid.WalkSpeed = 16
			end)
		end
	end

	if Rayfield and Rayfield.Destroy then
		pcall(function()
			Rayfield:Destroy()
		end)
	end
end

---------------------------------------
-- RAYFIELD UI (5 TABS)
---------------------------------------
Rayfield = loadstring(game:HttpGet("https://sirius.menu/rayfield"))()

Window = Rayfield:CreateWindow({
	Name = "Zach's Service Station",
	LoadingTitle = "Zach's Service Station",
	LoadingSubtitle = "Auto Farm & Utility",
	ConfigurationSaving = {
		Enabled = true,
		FolderName = CONFIG_FOLDER,
		FileName = "MainConfig",
	},
})

-- TAB 1: CHECKOUT
local CheckoutTab = Window:CreateTab("Checkout", 4483362458)

CheckoutTab:CreateSection("Status & Statistik")
StatusParagraph = CheckoutTab:CreateParagraph({
	Title = "Status & Statistik",
	Content = "Status: Standby\nCheckout: 0 | Pump: 0 | Clean: 0 | Restock: 0 | Crank: 0 | Thief: 0 | Paycheck: 0 | Orders: 0 (Total: 0)",
})

CheckoutTab:CreateButton({
	Name = "Reset Counter",
	Callback = function()
		Stats.Checkout = 0
		Stats.Pump = 0
		Stats.Clean = 0
		Stats.Restock = 0
		Stats.Crank = 0
		Stats.Thief = 0
		Stats.Paycheck = 0
		Stats.Orders = 0
		LastStatusRender = ""
		updateStatusUI()
	end,
})

CheckoutTab:CreateSection("Auto Cashier")
AutoCashierToggle = CheckoutTab:CreateToggle({
	Name = "Auto Cashier (Teleport + Auto Scan + Auto Exit)",
	CurrentValue = false,
	Flag = "AutoCashierToggle",
	Callback = function(Value)
		AutoCashier = Value
		if not AutoCashier and CheckoutSessionId ~= nil and CheckoutAutoManaged then
			stopCheckoutSession(true)
			updateStatusUI("Auto Cashier Dimatikan -> Keluar Kasir")
		end
	end,
})

CheckoutTab:CreateSlider({
	Name = "Idle Exit Delay",
	Range = { 0.5, 5 },
	Increment = 0.25,
	Suffix = "sec",
	CurrentValue = 1.5,
	Flag = "CheckoutIdleExitSlider",
	Callback = function(Value)
		CheckoutIdleExitDelay = Value
	end,
})

-- TAB 2: STATION AUTO
local StationTab = Window:CreateTab("Station Auto", 4483362458)

StationTab:CreateSection("Pergerakan & Timing")
StationTab:CreateToggle({
	Name = "Auto Teleport",
	CurrentValue = true,
	Flag = "AutoTeleportToggle",
	Callback = function(Value)
		AutoTeleport = Value
	end,
})

StationTab:CreateSlider({
	Name = "Station Action Delay",
	Range = { 0, 3 },
	Increment = 0.05,
	Suffix = "sec",
	CurrentValue = 0.35,
	Flag = "StationDelaySlider",
	Callback = function(Value)
		StationDelay = Value
	end,
})

StationTab:CreateSection("Tugas Stasiun (Prioritas: Checkout > Pump > Clean > Restock)")
StationTab:CreateToggle({
	Name = "Auto Pump Gas",
	CurrentValue = false,
	Flag = "AutoPumpToggle",
	Callback = function(Value)
		AutoPump = Value
	end,
})

StationTab:CreateToggle({
	Name = "Auto Repair Pump",
	CurrentValue = false,
	Flag = "AutoRepairPumpToggle",
	Callback = function(Value)
		AutoRepairPump = Value
	end,
})

StationTab:CreateToggle({
	Name = "Auto Wash Windshield",
	CurrentValue = false,
	Flag = "AutoWindshieldToggle",
	Callback = function(Value)
		AutoWashWindshield = Value
	end,
})

StationTab:CreateToggle({
	Name = "Auto Clean, Trash & Dumpster",
	CurrentValue = false,
	Flag = "AutoCleanToggle",
	Callback = function(Value)
		AutoClean = Value
	end,
})

StationTab:CreateToggle({
	Name = "Auto Restock Rak (2-Tahap)",
	CurrentValue = false,
	Flag = "AutoRestockToggle",
	Callback = function(Value)
		AutoRestock = Value
		if not AutoRestock and RestockSessionId ~= nil and RestockAutoManaged then
			stopRestockSession(true)
			updateStatusUI("Auto Restock Dimatikan -> Stop Minigame")
		end
	end,
})

StationTab:CreateToggle({
	Name = "Auto Stop Thief (Tangkap Pencuri)",
	CurrentValue = false,
	Flag = "AutoStopThiefToggle",
	Callback = function(Value)
		AutoStopThief = Value
	end,
})

StationTab:CreateSection("Crank Generator (Listrik)")
StationTab:CreateToggle({
	Name = "Auto Perfect Crank (Minigame)",
	CurrentValue = false,
	Flag = "AutoCrankMinigameToggle",
	Callback = function(Value)
		AutoCrankMinigame = Value
	end,
})

StationTab:CreateToggle({
	Name = "Auto Start Crank (Saat Listrik Rendah)",
	CurrentValue = false,
	Flag = "AutoStartCrankToggle",
	Callback = function(Value)
		AutoStartCrank = Value
	end,
})

StationTab:CreateSlider({
	Name = "Crank Power Threshold",
	Range = { 10, 95 },
	Increment = 5,
	Suffix = "%",
	CurrentValue = 80,
	Flag = "CrankThresholdSlider",
	Callback = function(Value)
		CrankStartThreshold = Value / 100
	end,
})

-- TAB 3: SHOP & STOCK
do
local ShopTab = Window:CreateTab("Shop & Stock", 4483362458)

ShopTab:CreateSection("Proyeksi Profit & Bills (1 Shift)")
ShopState.ProfitParagraph = ShopTab:CreateParagraph({
	Title = "Proyeksi Profit & Bills (1 Shift)",
	Content = "Memuat data kas stasiun & estimasi bills...",
})

ShopState.StatusParagraph = ShopTab:CreateParagraph({
	Title = "Status Auto Buy Stock",
	Content = "Belum ada order otomatis.",
})

ShopTab:CreateButton({
	Name = "Cek & Beli Stock Sekarang",
	Callback = function()
		ShopController.stepAutoBuyStock(true)
	end,
})

ShopTab:CreateButton({
	Name = "Reset Proyeksi Shift",
	Callback = function()
		ShopState.ShiftDay = nil
		ShopState.ShiftStartMoney = nil
		ShopState.ShiftOrderCount = 0
		ShopState.ShiftOrderCost = 0
		ShopState.ShiftProjectedRevenue = 0
		ShopState.ShiftProjectedGrossProfit = 0
		ShopController.updateShiftProfitUI(true)
	end,
})

ShopTab:CreateSection("Auto Buy Stock & Diskon")
ShopTab:CreateToggle({
	Name = "Auto Buy Low Stock (Gudang Menipis)",
	CurrentValue = false,
	Flag = "AutoBuyLowStockToggle",
	Callback = function(Value)
		ShopConfig.LowStockEnabled = Value
	end,
})

ShopTab:CreateSlider({
	Name = "Trigger Low Stock",
	Range = { 0, 80 },
	Increment = 5,
	Suffix = "%",
	CurrentValue = 25,
	Flag = "AutoBuyLowStockPctSlider",
	Callback = function(Value)
		ShopConfig.LowStockPct = Value
	end,
})

ShopTab:CreateSlider({
	Name = "Target Isi Low Stock (Toko/Garage)",
	Range = { 20, 100 },
	Increment = 5,
	Suffix = "%",
	CurrentValue = 50,
	Flag = "AutoBuyTargetFillLowSlider",
	Callback = function(Value)
		ShopConfig.TargetFillLowPct = Value
	end,
})

ShopTab:CreateToggle({
	Name = "Auto Buy Diskon (Otomatis)",
	CurrentValue = false,
	Flag = "AutoBuyDiscountToggle",
	Callback = function(Value)
		ShopConfig.DiscountEnabled = Value
	end,
})

ShopTab:CreateSlider({
	Name = "Minimal Diskon %",
	Range = { 5, 60 },
	Increment = 5,
	Suffix = "%",
	CurrentValue = 15,
	Flag = "AutoBuyMinDiscountSlider",
	Callback = function(Value)
		ShopConfig.MinDiscountPct = Value
	end,
})

ShopTab:CreateSlider({
	Name = "Target Isi Diskon (Toko/Garage)",
	Range = { 20, 100 },
	Increment = 5,
	Suffix = "%",
	CurrentValue = 60,
	Flag = "AutoBuyTargetFillDiscountSlider",
	Callback = function(Value)
		ShopConfig.TargetFillDiscountPct = Value
	end,
})

ShopTab:CreateSection("Filter Kategori Produk")
ShopTab:CreateToggle({
	Name = "Beli Produk Toko (General)",
	CurrentValue = true,
	Flag = "AutoBuyCatGeneralToggle",
	Callback = function(Value)
		ShopConfig.CatGeneral = Value
	end,
})

ShopTab:CreateToggle({
	Name = "Beli Fuel / BBM (Auto 100% Full)",
	CurrentValue = true,
	Flag = "AutoBuyCatFuelToggle",
	Callback = function(Value)
		ShopConfig.CatFuel = Value
	end,
})

ShopTab:CreateToggle({
	Name = "Beli Sparepart Garage",
	CurrentValue = false,
	Flag = "AutoBuyCatGarageToggle",
	Callback = function(Value)
		ShopConfig.CatGarage = Value
	end,
})

ShopTab:CreateSection("Alokasi Budget (% Kas Bebas)")
ShopTab:CreateSlider({
	Name = "Max Belanja per Siklus (% Kas Bebas)",
	Range = { 10, 100 },
	Increment = 5,
	Suffix = "%",
	CurrentValue = 60,
	Flag = "AutoBuyMaxCyclePctSlider",
	Callback = function(Value)
		ShopConfig.MaxCyclePct = Value
		ShopController.updateShiftProfitUI(true)
	end,
})

ShopTab:CreateSlider({
	Name = "Budget Low Stock Toko",
	Range = { 0, 100 },
	Increment = 5,
	Suffix = "%",
	CurrentValue = 40,
	Flag = "AutoBuyBudgetGeneralSlider",
	Callback = function(Value)
		ShopConfig.BudgetGeneralPct = Value
	end,
})

ShopTab:CreateSlider({
	Name = "Budget Fuel / BBM",
	Range = { 0, 100 },
	Increment = 5,
	Suffix = "%",
	CurrentValue = 35,
	Flag = "AutoBuyBudgetFuelSlider",
	Callback = function(Value)
		ShopConfig.BudgetFuelPct = Value
	end,
})

ShopTab:CreateSlider({
	Name = "Budget Barang Diskon (Strict)",
	Range = { 0, 100 },
	Increment = 5,
	Suffix = "%",
	CurrentValue = 15,
	Flag = "AutoBuyBudgetDiscountSlider",
	Callback = function(Value)
		ShopConfig.BudgetDiscountPct = Value
	end,
})

ShopTab:CreateSlider({
	Name = "Budget Sparepart Garage",
	Range = { 0, 100 },
	Increment = 5,
	Suffix = "%",
	CurrentValue = 10,
	Flag = "AutoBuyBudgetGarageSlider",
	Callback = function(Value)
		ShopConfig.BudgetGaragePct = Value
	end,
})

ShopTab:CreateSection("Pembayaran, Pengiriman & Proteksi Bills")
ShopTab:CreateDropdown({
	Name = "Sumber Dana Pembelian",
	Options = { "Station Only", "Auto (Station -> Wallet)", "Wallet Only" },
	CurrentOption = { "Station Only" },
	MultipleOptions = false,
	Flag = "AutoBuyPaymentDropdown",
	Callback = function(Value)
		local selected = Value
		if type(Value) == "table" then
			selected = Value[1]
		end
		if type(selected) == "string" and selected ~= "" then
			ShopConfig.PaymentMode = selected
		end
	end,
})

ShopTab:CreateToggle({
	Name = "Quick Delivery (Pengiriman Cepat +Fee)",
	CurrentValue = false,
	Flag = "AutoBuyQuickDeliveryToggle",
	Callback = function(Value)
		ShopConfig.QuickDelivery = Value
	end,
})

ShopTab:CreateSlider({
	Name = "Buffer Cadangan Est. Bills",
	Range = { 100, 200 },
	Increment = 10,
	Suffix = "%",
	CurrentValue = 120,
	Flag = "AutoBuyBillsBufferSlider",
	Callback = function(Value)
		ShopConfig.BillsBufferPct = Value
		ShopController.updateShiftProfitUI(true)
	end,
})

ShopTab:CreateSlider({
	Name = "Reserve Money (Batas Kas Aman)",
	Range = { 0, 1000 },
	Increment = 10,
	Suffix = "$",
	CurrentValue = 50,
	Flag = "AutoBuyReserveSlider",
	Callback = function(Value)
		ShopConfig.ReserveMoney = Value
		ShopController.updateShiftProfitUI(true)
	end,
})

end

-- TAB 4: PLAYER & ESP
local PlayerTab = Window:CreateTab("Player & ESP", 4483362458)

PlayerTab:CreateSection("Karakter & Utility")
PlayerTab:CreateSlider({
	Name = "WalkSpeed",
	Range = { 16, 200 },
	Increment = 1,
	Suffix = "Speed",
	CurrentValue = 16,
	Flag = "SpeedSlider",
	Callback = function(Value)
		CurrentWalkSpeed = Value
		local character = LocalPlayer and LocalPlayer.Character
		if character then
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				humanoid.WalkSpeed = CurrentWalkSpeed
			end
		end
	end,
})

PlayerTab:CreateToggle({
	Name = "Instant ProximityPrompt",
	CurrentValue = false,
	Flag = "PromptToggle",
	Callback = function(Value)
		PromptEnabled = Value
		applyInstantPrompts()
	end,
})

PlayerTab:CreateToggle({
	Name = "Anti-AFK",
	CurrentValue = true,
	Flag = "AntiAfkToggle",
	Callback = function(Value)
		AntiAfkEnabled = Value
	end,
})

PlayerTab:CreateToggle({
	Name = "Auto Drink BloxBull (Stamina)",
	CurrentValue = false,
	Flag = "AutoBloxBullToggle",
	Callback = function(Value)
		AutoBuyBloxBull = Value
	end,
})

PlayerTab:CreateSlider({
	Name = "BloxBull Stamina Threshold",
	Range = { 10, 80 },
	Increment = 5,
	Suffix = "Stamina",
	CurrentValue = 25,
	Flag = "BloxBullStaminaSlider",
	Callback = function(Value)
		BloxBullMinStamina = Value
	end,
})

PlayerTab:CreateToggle({
	Name = "Auto Claim Paycheck",
	CurrentValue = false,
	Flag = "AutoClaimPaycheckToggle",
	Callback = function(Value)
		AutoClaimPaycheck = Value
	end,
})

PlayerTab:CreateSection("Visuals / ESP (Maks. 25 Highlight)")
PlayerTab:CreateToggle({
	Name = "Aktifkan ESP Highlight",
	CurrentValue = false,
	Flag = "EspMasterToggle",
	Callback = function(Value)
		EspEnabled = Value
		if EspEnabled then
			refreshHighlights()
		else
			clearHighlights()
		end
	end,
})

PlayerTab:CreateToggle({
	Name = "ESP Checkout (Hijau)",
	CurrentValue = true,
	Flag = "EspCheckoutToggle",
	Callback = function(Value)
		EspCategories.checkout = Value
		if EspEnabled then
			refreshHighlights()
		end
	end,
})

PlayerTab:CreateToggle({
	Name = "ESP Pump Gas (Oranye)",
	CurrentValue = true,
	Flag = "EspPumpToggle",
	Callback = function(Value)
		EspCategories.pump = Value
		if EspEnabled then
			refreshHighlights()
		end
	end,
})

PlayerTab:CreateToggle({
	Name = "ESP Clean / Trash (Merah)",
	CurrentValue = true,
	Flag = "EspCleanToggle",
	Callback = function(Value)
		EspCategories.clean = Value
		if EspEnabled then
			refreshHighlights()
		end
	end,
})

PlayerTab:CreateToggle({
	Name = "ESP Restock (Biru)",
	CurrentValue = true,
	Flag = "EspRestockToggle",
	Callback = function(Value)
		EspCategories.restock = Value
		if EspEnabled then
			refreshHighlights()
		end
	end,
})

-- TAB 5: SETTINGS & DEBUG
local SettingsTab = Window:CreateTab("Settings & Debug", 4483362458)

SettingsTab:CreateSection("Keybinds")
SettingsTab:CreateKeybind({
	Name = "Toggle Auto Cashier",
	CurrentKeybind = "F",
	HoldToInteract = false,
	Flag = "AutoCashierKeybind",
	Callback = function()
		if AutoCashierToggle and AutoCashierToggle.Set then
			AutoCashierToggle:Set(not AutoCashier)
		else
			AutoCashier = not AutoCashier
		end
	end,
})

SettingsTab:CreateKeybind({
	Name = "Pause / Resume Semua Auto Farm",
	CurrentKeybind = "G",
	HoldToInteract = false,
	Flag = "PauseAllKeybind",
	Callback = function()
		AutoFarmPaused = not AutoFarmPaused
		if AutoFarmPaused then
			if CheckoutSessionId ~= nil and CheckoutAutoManaged then
				stopCheckoutSession(true)
			end
			if RestockSessionId ~= nil and RestockAutoManaged then
				stopRestockSession(true)
			end
			updateStatusUI("PAUSED (Tekan G untuk lanjut)")
		else
			updateStatusUI("Standby")
		end
		Rayfield:Notify({
			Title = "Auto Farm",
			Content = AutoFarmPaused and "Semua Auto Farm di-pause." or "Auto Farm dilanjutkan.",
			Duration = 2,
		})
	end,
})

SettingsTab:CreateSection("Debug Prompt Scanner")
SettingsTab:CreateButton({
	Name = "Scan Semua ProximityPrompt Aktif",
	Callback = function()
		runDebugPromptScan()
	end,
})

DebugResultParagraph = SettingsTab:CreateParagraph({
	Title = "Hasil Scan Terakhir",
	Content = "Belum ada scan. Klik tombol di atas untuk memindai Workspace.",
})

SettingsTab:CreateSection("Kontrol GUI")
SettingsTab:CreateButton({
	Name = "Delete GUI (Full Cleanup)",
	Callback = function()
		fullCleanup()
	end,
})

updateStatusUI("Standby")
ShopController.updateShiftProfitUI(true)
pcall(function()
	Rayfield:LoadConfiguration()
end)
