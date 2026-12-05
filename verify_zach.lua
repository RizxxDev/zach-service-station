-- Mock Roblox Harness to verify zach_service_station.lua (Real ProductHandler Auto Cashier + Station Systems)
local SCRIPT_DIR = (debug.getinfo(1, "S").source or ""):match("^@(.*[/\\])") or ""
local TARGET_SCRIPT = SCRIPT_DIR .. "zach_service_station.lua"

local function assertEq(actual, expected, msg)
	if actual ~= expected then
		error(string.format("ASSERTION FAILED (%s): expected %s, got %s", msg or "?", tostring(expected), tostring(actual)))
	end
end

local function assertTrue(cond, msg)
	if not cond then
		error("ASSERTION FAILED: " .. tostring(msg or "?"))
	end
end

-- Static Legacy Audit
do
	local f = assert(io.open(TARGET_SCRIPT, "r"), "Failed to open " .. TARGET_SCRIPT)
	local src = f:read("*a")
	f:close()
	local forbidden = {
		"PosKasir1",
		"PosKasir2",
		"positions.json",
		"ScanAllRegisters",
		"ScanDelay",
		"getRegisterClosestTo",
		"executeCheckoutItems",
		"AutoCheckoutMinigameToggle",
		"local AutoCheckoutMinigame",
		'Workspace:FindFirstChild("Checkouts")',
		"isDescendantOfCheckouts",
		"KasirPosParagraph",
		"HttpService",
		"hasPendingStationWork",
	}
	for _, pat in ipairs(forbidden) do
		assertEq(string.find(src, pat, 1, true), nil, "Legacy symbol still present: " .. pat)
	end
end

-- Deterministic mock os.clock
local fakeClock = 100
local origClock = os.clock
os.clock = function()
	return fakeClock
end

-- Simple Vector3 & CFrame mocks
Vector3 = {}
local Vector3MT = {
	__add = function(a, b) return Vector3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end,
	__sub = function(a, b) return Vector3.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end,
	__index = function(t, k)
		if k == "Magnitude" then
			return math.sqrt(t.X * t.X + t.Y * t.Y + t.Z * t.Z)
		end
		return Vector3[k]
	end,
}
function Vector3.new(x, y, z)
	return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vector3MT)
end

Vector2 = {}
function Vector2.new(x, y)
	return { X = x or 0, Y = y or 0 }
end

Color3 = {}
function Color3.fromRGB(r, g, b)
	return { R = r, G = g, B = b }
end

CFrame = {}
local CFrameMT = {
	__add = function(a, v)
		return CFrame.new(a.Position.X + v.X, a.Position.Y + v.Y, a.Position.Z + v.Z)
	end,
	__mul = function(a, b)
		return CFrame.new(a.Position.X + b.Position.X, a.Position.Y + b.Position.Y, a.Position.Z + b.Z)
	end,
	__index = function(t, k)
		if k == "X" then return t.Position.X end
		if k == "Y" then return t.Position.Y end
		if k == "Z" then return t.Position.Z end
		return CFrame[k]
	end,
}
function CFrame.new(x, y, z, ...)
	if type(x) == "table" and x.X then
		return setmetatable({ Position = x, comps = { x.X, x.Y, x.Z, 1,0,0, 0,1,0, 0,0,1 } }, CFrameMT)
	end
	local rest = { ... }
	local comps = { x or 0, y or 0, z or 0 }
	if #rest == 9 then
		for i = 1, 9 do comps[3 + i] = rest[i] end
	else
		local id = { 1,0,0, 0,1,0, 0,0,1 }
		for i = 1, 9 do comps[3 + i] = id[i] end
	end
	return setmetatable({ Position = Vector3.new(comps[1], comps[2], comps[3]), comps = comps }, CFrameMT)
end
function CFrame:GetComponents()
	return table.unpack(self.comps)
end

local function newSignal()
	local listeners = {}
	return {
		Connect = function(_, fn)
			local entry = { fn = fn, connected = true }
			table.insert(listeners, entry)
			return {
				Disconnect = function()
					entry.connected = false
				end,
			}
		end,
		Fire = function(_, ...)
			for _, entry in ipairs(listeners) do
				if entry.connected then
					entry.fn(...)
				end
			end
		end,
		CountConnected = function()
			local c = 0
			for _, e in ipairs(listeners) do
				if e.connected then c = c + 1 end
			end
			return c
		end,
	}
end

local Workspace
local createdHighlights = {}
local taggedMap = {}

local function addTag(inst, tag)
	taggedMap[tag] = taggedMap[tag] or {}
	table.insert(taggedMap[tag], inst)
end

local function makeInstance(className, name, parent)
	local inst
	inst = {
		ClassName = className,
		Name = name or className,
		Parent = nil,
		Children = {},
		Attributes = {},
		Enabled = true,
		Anchored = false,
		HoldDuration = 1.5,
		MaxActivationDistance = 10,
		ActionText = "",
		ObjectText = "",
		WalkSpeed = 16,
		Health = 100,
		Sit = false,
		Transparency = 0,
		CFrame = CFrame.new(0, 0, 0),
		WorldCFrame = CFrame.new(0, 0, 0),
		GetAttribute = function(self, k)
			return self.Attributes[k]
		end,
		SetAttribute = function(self, k, v)
			self.Attributes[k] = v
		end,
		IsA = function(self, c)
			if c == "BasePart" and (self.ClassName == "Part" or self.ClassName == "BasePart") then
				return true
			end
			return self.ClassName == c
		end,
		FindFirstChild = function(self, childName, recursive)
			for _, ch in ipairs(self.Children) do
				if ch.Name == childName then return ch end
			end
			if recursive then
				for _, ch in ipairs(self.Children) do
					local found = ch:FindFirstChild(childName, true)
					if found then return found end
				end
			end
			return nil
		end,
		FindFirstChildOfClass = function(self, cls)
			for _, ch in ipairs(self.Children) do
				if ch:IsA(cls) then return ch end
			end
			return nil
		end,
		FindFirstAncestorWhichIsA = function(self, cls)
			local curr = self.Parent
			while curr do
				if curr:IsA(cls) then return curr end
				curr = curr.Parent
			end
			return nil
		end,
		FindFirstAncestorOfClass = function(self, cls)
			local curr = self.Parent
			while curr do
				if curr.ClassName == cls then return curr end
				curr = curr.Parent
			end
			return nil
		end,
		WaitForChild = function(self, childName)
			return self:FindFirstChild(childName)
		end,
		GetChildren = function(self)
			local copy = {}
			for i, v in ipairs(self.Children) do copy[i] = v end
			return copy
		end,
		GetDescendants = function(self)
			local out = {}
			local function walk(node)
				for _, ch in ipairs(node.Children) do
					table.insert(out, ch)
					walk(ch)
				end
			end
			walk(self)
			return out
		end,
		IsDescendantOf = function(self, target)
			local curr = self.Parent
			while curr do
				if curr == target then return true end
				curr = curr.Parent
			end
			return false
		end,
		GetPivot = function(self)
			if self.ClassName == "Model" and self.PivotCF then
				return self.PivotCF
			end
			return self.CFrame
		end,
		GetFullName = function(self)
			local names = { self.Name }
			local curr = self.Parent
			while curr do
				table.insert(names, 1, curr.Name)
				curr = curr.Parent
			end
			return table.concat(names, ".")
		end,
		Destroy = function(self)
			local childrenCopy = {}
			for i, ch in ipairs(self.Children) do childrenCopy[i] = ch end
			for _, ch in ipairs(childrenCopy) do
				ch:Destroy()
			end
			if self.Parent then
				for i, ch in ipairs(self.Parent.Children) do
					if ch == self then
						table.remove(self.Parent.Children, i)
						break
					end
				end
				if Workspace and self:IsDescendantOf(Workspace) then
					Workspace.DescendantRemoving:Fire(self)
				end
				self.Parent = nil
			end
		end,
	}

	setmetatable(inst, {
		__index = function(t, k)
			if k == "Position" then
				return t.CFrame.Position
			elseif k == "WorldPosition" then
				return t.WorldCFrame.Position
			end
			return nil
		end,
		__newindex = function(t, k, v)
			if k == "Position" then
				rawset(t, "CFrame", CFrame.new(v))
			elseif k == "WorldPosition" then
				rawset(t, "WorldCFrame", CFrame.new(v))
			else
				rawset(t, k, v)
			end
		end,
	})

	if parent then
		inst.Parent = parent
		table.insert(parent.Children, inst)
		if Workspace and (parent == Workspace or inst:IsDescendantOf(Workspace)) then
			local function fireAdded(node)
				Workspace.DescendantAdded:Fire(node)
				for _, sub in ipairs(node.Children) do
					fireAdded(sub)
				end
			end
			fireAdded(inst)
		end
	end
	return inst
end

Instance = {
	new = function(cls)
		local obj = makeInstance(cls, cls, nil)
		if cls == "Highlight" then
			table.insert(createdHighlights, obj)
		end
		return setmetatable(obj, {
			__newindex = function(t, k, v)
				rawset(t, k, v)
				if k == "Parent" and v ~= nil then
					table.insert(v.Children, t)
				end
			end,
		})
	end,
}

local function resetWorldAndRun()
	fakeClock = 100
	createdHighlights = {}
	taggedMap = {}

	local serverTime = 1000
	Workspace = makeInstance("Workspace", "Workspace", nil)
	Workspace.DescendantAdded = newSignal()
	Workspace.DescendantRemoving = newSignal()
	Workspace.GetServerTimeNow = function()
		return serverTime
	end

	local char = makeInstance("Model", "PlayerChar", Workspace)
	local hrp = makeInstance("Part", "HumanoidRootPart", char)
	hrp.CFrame = CFrame.new(0, 3, 0)
	local hum = makeInstance("Humanoid", "Humanoid", char)

	local localPlayer = {
		Name = "Tester",
		Character = char,
		CharacterAdded = newSignal(),
		Idled = newSignal(),
		Attributes = {
			Stamina = 80,
			Money = 300,
			Permission_PuchaseStock = true,
			Permission_CommissionBypass = true,
		},
		GetAttribute = function(self, k) return self.Attributes[k] end,
		SetAttribute = function(self, k, v) self.Attributes[k] = v end,
	}

	local playersSvc = {
		LocalPlayer = localPlayer,
		GetPlayerFromCharacter = function(_, m)
			if m == char then return localPlayer end
			return nil
		end,
	}

	local collectionSvc = {
		GetTagged = function(_, tag)
			return taggedMap[tag] or {}
		end,
	}

	local proximitySvc = {
		Enabled = true,
	}

	local runSvc = {
		Heartbeat = newSignal(),
	}

	local replicatedStorage = makeInstance("ReplicatedStorage", "ReplicatedStorage", nil)
	local remotesFolder = makeInstance("Folder", "Remotes", replicatedStorage)
	local crankFires = {}
	local crankRemote = makeInstance("RemoteEvent", "CrankGenerator", remotesFolder)
	crankRemote.OnClientEvent = newSignal()
	crankRemote.FireServer = function(_, action, sessionId, cycle, ts)
		table.insert(crankFires, { action = action, id = sessionId, cycle = cycle, ts = ts })
	end

	local mainRemoteFires = {}
	local mainRemote = makeInstance("RemoteEvent", "Remote", replicatedStorage)
	mainRemote.FireServer = function(_, action, arg)
		table.insert(mainRemoteFires, { action = action, arg = arg })
	end

	local productHandlerMod = makeInstance("ModuleScript", "ProductHandler", replicatedStorage)
	local phMinigame = makeInstance("Folder", "Minigame", productHandlerMod)
	local checkoutMinigameFires = {}
	local checkoutMinigameRemote = makeInstance("RemoteEvent", "MinigameRemote", phMinigame)
	checkoutMinigameRemote.OnClientEvent = newSignal()
	checkoutMinigameRemote.FireServer = function(_, action, id, seq, ts)
		table.insert(checkoutMinigameFires, { action = action, id = id, seq = seq, ts = ts })
	end

	local timePayoutMod = makeInstance("ModuleScript", "TimePayout", replicatedStorage)
	local timePayoutFires = {}
	local timePayoutRemote = makeInstance("RemoteEvent", "Event", timePayoutMod)
	timePayoutRemote.OnClientEvent = newSignal()
	timePayoutRemote.FireServer = function(_, action, token)
		table.insert(timePayoutFires, { action = action, token = token })
	end

	local paycheckMod = makeInstance("ModuleScript", "Paycheck", replicatedStorage)
	local paycheckReceiptRemote = makeInstance("RemoteEvent", "Event", paycheckMod)
	paycheckReceiptRemote.OnClientEvent = newSignal()

	local dhMod = makeInstance("ModuleScript", "DeliveryAndHandling", replicatedStorage)
	local dhMinigame = makeInstance("ModuleScript", "Minigame", dhMod)
	local restockMinigameFires = {}
	local restockMinigameRemote = makeInstance("RemoteEvent", "MinigameRemote", dhMinigame)
	restockMinigameRemote.OnClientEvent = newSignal()
	restockMinigameRemote.FireServer = function(_, action, id, seq, ts)
		table.insert(restockMinigameFires, { action = action, id = id, seq = seq, ts = ts })
	end

	local boxFuncInvokes = {}
	local boxFunc = makeInstance("RemoteFunction", "BoxFunc", remotesFolder)
	boxFunc.InvokeServer = function(_, action, args)
		table.insert(boxFuncInvokes, { action = action, args = args })
		if action == "PlaceAtShelf" then
			local validPart = args[2]
			validPart:SetAttribute("Amount", validPart:GetAttribute("Max"))
			local box = char:FindFirstChild("RestockBox")
			if box then box:Destroy() end
			localPlayer:SetAttribute("TaskLock", nil)
		end
		return true
	end

	local shopFuncInvokes = {}
	local shopFuncResult = true
	local shopFunc = makeInstance("RemoteFunction", "ShopFunc", remotesFolder)
	shopFunc.InvokeServer = function(_, action, payload)
		table.insert(shopFuncInvokes, { action = action, payload = payload })
		return shopFuncResult
	end

	local assetsFolder = makeInstance("Folder", "Assets", replicatedStorage)
	local productsFolder = makeInstance("Folder", "Products", assetsFolder)

	local virtualUserClicks = 0
	local virtualUserSvc = {
		CaptureController = function() end,
		ClickButton2 = function() virtualUserClicks = virtualUserClicks + 1 end,
	}

	-- Dynamic station structures
	Workspace:SetAttribute("Day", 1)
	Workspace:SetAttribute("GameClockTime", 12)
	local dynamic = makeInstance("Folder", "Dynamic", Workspace)
	local fuelTanks = makeInstance("Folder", "FuelTanks", dynamic)
	fuelTanks:SetAttribute("Gasoline87", 100)
	fuelTanks:SetAttribute("Electricity", 10)
	fuelTanks:SetAttribute("Electricity_Max", 100)
	local station = makeInstance("Folder", "Station", dynamic)
	station:SetAttribute("Money", 500)
	station:SetAttribute("EstBills", 50)
	local toilet = makeInstance("Model", "Toilet", station)
	toilet:SetAttribute("InUse", false)
	local toiletPart = makeInstance("Part", "Bowl", toilet)
	local toiletProx = makeInstance("Part", "Prox", toiletPart)
	local toiletDirt = makeInstance("Part", "Dirt", toiletPart)
	toiletDirt.Transparency = 0.2
	local pToilet = makeInstance("ProximityPrompt", "Clean", toiletProx)
	pToilet.ObjectText = "Customer Toilet"
	pToilet.ActionText = "Clean"
	pToilet.HoldDuration = 1.0
	toiletProx.Position = Vector3.new(25, 3, 25)

	-- Real Tagged Checkout Registers (starts EMPTY - no customers waiting!)
	local function createRegister(name, pos)
		local reg = makeInstance("Model", name, Workspace)
		reg.PivotCF = CFrame.new(pos)
		addTag(reg, "Checkout")
		reg:SetAttribute("PowerPowered", true)
		reg:SetAttribute("PowerEnabled", true)
		reg:SetAttribute("Broken", false)
		reg:SetAttribute("InUse", false)
		local rcRoot = makeInstance("Part", "Root", reg)
		rcRoot.Position = pos
		local rcWork = makeInstance("Attachment", "WorkPosition", rcRoot)
		rcWork.WorldCFrame = CFrame.new(pos)
		local rcPromptHolder = makeInstance("Folder", "Prompt", rcRoot)
		local pStartScan = makeInstance("ProximityPrompt", "StartScanning", rcPromptHolder)
		pStartScan.HoldDuration = 1.2
		pStartScan.Enabled = true
		local itemsFolder = makeInstance("Folder", "Items", reg)
		return reg, itemsFolder, pStartScan
	end

	local realCheckout1, realItems1, pStartScan1 = createRegister("Checkout_1", Vector3.new(4, 3, -3))
	local realCheckout2, realItems2, pStartScan2 = createRegister("Checkout_2", Vector3.new(4, 3, -9))
	local realCheckout3, realItems3, pStartScan3 = createRegister("Checkout_3", Vector3.new(50, 3, 50))

	-- Customers in Workspace.Misc.Customers
	local miscFolder = makeInstance("Folder", "Misc", Workspace)
	local customersFolder = makeInstance("Folder", "Customers", miscFolder)
	local cust1 = makeInstance("Model", "Cust1", customersFolder)
	cust1:SetAttribute("Stealing", false)
	local cust2 = makeInstance("Model", "Cust2", customersFolder)
	cust2:SetAttribute("Stealing", false)
	local cust3 = makeInstance("Model", "Cust3", customersFolder)
	cust3:SetAttribute("Stealing", false)

	local thiefModel = makeInstance("Model", "ThiefCustomer", customersFolder)
	thiefModel:SetAttribute("Stealing", false)
	local thiefHrp = makeInstance("Part", "HumanoidRootPart", thiefModel)
	thiefHrp.Position = Vector3.new(-40, 3, 10)
	thiefModel.PrimaryPart = thiefHrp
	local pStopThief = makeInstance("ProximityPrompt", "StopThief", thiefHrp)
	pStopThief.Enabled = true

	-- Real FuelPump & RefuelingCar (FuelHandler)
	local pump1 = makeInstance("Model", "FuelPump1", Workspace)
	addTag(pump1, "FuelPump")
	pump1:SetAttribute("Type", "Gasoline87")
	pump1:SetAttribute("PowerEnabled", true)
	pump1:SetAttribute("PowerPowered", true)
	pump1:SetAttribute("Broken", false)
	local pump1Root = makeInstance("Part", "Root", pump1)
	pump1Root.Position = Vector3.new(20, 3, 0)
	local pump1Work = makeInstance("Attachment", "WorkPosition", pump1Root)
	pump1Work.WorldCFrame = CFrame.new(18, 3, 0)
	local pump1Prox = makeInstance("Part", "ProximityPoint", pump1)
	pump1Prox.Position = Vector3.new(20, 3, 0)
	local pRepairPump = makeInstance("ProximityPrompt", "RepairPump", pump1Prox)
	pRepairPump.Enabled = false

	local car1 = makeInstance("Model", "Car1", Workspace)
	addTag(car1, "RefuelingCar")
	car1:SetAttribute("RequiredFuel", 10)
	car1:SetAttribute("IsRefilling", false)
	car1:SetAttribute("IsRefueld", false)
	car1:SetAttribute("AwaitingFuelFinish", false)
	car1:SetAttribute("WindshieldWashed", false)
	local car1Root = makeInstance("Part", "Root", car1)
	local car1PumpVal = makeInstance("ObjectValue", "Pump", car1Root)
	car1PumpVal.Value = pump1
	local washWinPos = makeInstance("Attachment", "WashWindow_Pos", car1Root)
	washWinPos.WorldCFrame = CFrame.new(21, 3, 2)
	local washWinPart = makeInstance("Part", "WashWindow", car1Root)
	washWinPart.Position = Vector3.new(21, 3, 2)
	local pWashWindshield = makeInstance("ProximityPrompt", "CleanWindshield", washWinPart)
	pWashWindshield.Enabled = true

	local car1Lid = makeInstance("Part", "Lid", car1)
	car1Lid.Position = Vector3.new(19, 3, 0)
	local pRefuel = makeInstance("ProximityPrompt", "Refuel", car1Lid)
	pRefuel.ActionText = "Refuel"
	pRefuel.HoldDuration = 1.0
	local pFinishFuel = makeInstance("ProximityPrompt", "FinishFuel", car1Lid)
	pFinishFuel.Enabled = false

	local washerStand = makeInstance("Model", "WindshieldWasher", Workspace)
	local washerPart = makeInstance("Part", "Stand", washerStand)
	washerPart.Position = Vector3.new(15, 3, 0)
	local pCleaningKit = makeInstance("ProximityPrompt", "CleaningKit", washerPart)
	pCleaningKit.Enabled = true

	-- Real TrashBin & Dumpster (JanitorHandler)
	local bin1 = makeInstance("Model", "TrashBin1", Workspace)
	addTag(bin1, "TrashBin")
	bin1:SetAttribute("State", 0.5)
	bin1:SetAttribute("IsEmptying", false)
	local bin1Root = makeInstance("Part", "Root", bin1)
	bin1Root.Position = Vector3.new(30, 3, 0)
	local bin1Work = makeInstance("Attachment", "WorkPosition", bin1Root)
	bin1Work.WorldCFrame = CFrame.new(29, 3, 0)
	local pEmptyBin = makeInstance("ProximityPrompt", "EmptyTrashbin", bin1Root)
	pEmptyBin.Enabled = true

	local dumpster1 = makeInstance("Model", "Dumpster1", Workspace)
	addTag(dumpster1, "Dumpster")
	dumpster1:SetAttribute("InUse", false)
	local dumpWork = makeInstance("Attachment", "WorkPosition", dumpster1)
	dumpWork.WorldCFrame = CFrame.new(-15, 3, 0)
	local dumpPart = makeInstance("Part", "Bin", dumpster1)
	dumpPart.Position = Vector3.new(-15, 3, 0)
	local pThrowTrash = makeInstance("ProximityPrompt", "ThrowTrashbag", dumpPart)
	pThrowTrash.Enabled = true

	-- Real Shelf & StorageBox (DeliveryAndHandling)
	local shelves = makeInstance("Folder", "Shelves", dynamic)
	local shelf1 = makeInstance("Model", "Shelf1", shelves)
	addTag(shelf1, "Shelf")
	local valid1 = makeInstance("Part", "Valid_1", shelf1)
	valid1.Position = Vector3.new(10, 3, 10)
	valid1:SetAttribute("CurrentProduct", "Cola")
	valid1:SetAttribute("Amount", 2)
	valid1:SetAttribute("Max", 10)

	local storageShelves = makeInstance("Folder", "StorageShelves", dynamic)
	local spot1 = makeInstance("Part", "Spot1", storageShelves)
	local box1 = makeInstance("Part", "Cola", spot1)
	addTag(box1, "StorageBox")
	box1.Position = Vector3.new(-20, 3, -20)
	box1:SetAttribute("Content", "Cola")
	box1:SetAttribute("Amount", 8)
	local proxPos1 = makeInstance("Part", "ProximityPos", box1)
	proxPos1.Position = Vector3.new(-20, 3, -20)
	local pPickUpBox = makeInstance("ProximityPrompt", "PickUp", proxPos1)
	pPickUpBox.Enabled = true

	-- Crank Generator (Upgraded)
	local crankerModel = makeInstance("Model", "FuelStorage_Cranker_Upgraded", Workspace)
	local crankerPart = makeInstance("Part", "Body", crankerModel)
	crankerPart.Position = Vector3.new(-30, 3, 15)
	local crankerWork = makeInstance("Attachment", "WorkPosition", crankerModel)
	crankerWork.WorldCFrame = CFrame.new(-28, 3, 15)
	local pCrank = makeInstance("ProximityPrompt", "CrankPrompt", crankerPart)
	pCrank.ActionText = "Crank"
	pCrank.Enabled = true

	-- BloxBull Vendor
	local vendorsFolder = makeInstance("Folder", "Vendors", dynamic)
	vendorsFolder:SetAttribute("Available", 5)
	local bloxModel = makeInstance("Model", "BloxBullVendor", Workspace)
	bloxModel:SetAttribute("InUse", false)
	local bloxRoot = makeInstance("Part", "Root", bloxModel)
	bloxRoot.Position = Vector3.new(-50, 3, -10)
	local bloxWork = makeInstance("Attachment", "WorkPosition", bloxRoot)
	bloxWork.WorldCFrame = CFrame.new(-48, 3, -10)
	local pBuyBloxBull = makeInstance("ProximityPrompt", "BuyBloxBull", bloxRoot)
	pBuyBloxBull.Enabled = true

	-- Rayfield UI Mock
	local uiState = {
		tabs = {},
		controls = {},
		destroyed = false,
		loadedConfig = false,
		notifications = {},
	}

	local RayfieldMock = {
		CreateWindow = function(_, opts)
			uiState.windowOpts = opts
			return {
				CreateTab = function(_, name)
					table.insert(uiState.tabs, name)
					local tab = {}
					function tab:CreateSection() end
					function tab:CreateParagraph(cfg)
						local obj = { Title = cfg.Title, Content = cfg.Content }
						function obj:Set(newCfg)
							obj.Title = newCfg.Title
							obj.Content = newCfg.Content
						end
						uiState.controls[cfg.Title] = obj
						return obj
					end
					function tab:CreateButton(cfg)
						uiState.controls[cfg.Name] = cfg
						return cfg
					end
					function tab:CreateToggle(cfg)
						local obj = {
							Name = cfg.Name,
							Value = cfg.CurrentValue,
							Callback = cfg.Callback,
							Set = function(self, v)
								self.Value = v
								cfg.Callback(v)
							end,
						}
						uiState.controls[cfg.Flag or cfg.Name] = obj
						return obj
					end
					function tab:CreateSlider(cfg)
						local obj = {
							Name = cfg.Name,
							Value = cfg.CurrentValue,
							Callback = cfg.Callback,
							Set = function(self, v)
								self.Value = v
								cfg.Callback(v)
							end,
						}
						uiState.controls[cfg.Flag or cfg.Name] = obj
						return obj
					end
					function tab:CreateDropdown(cfg)
						local obj = {
							Name = cfg.Name,
							Value = cfg.CurrentOption,
							Callback = cfg.Callback,
							Set = function(self, v)
								self.Value = v
								cfg.Callback(v)
							end,
						}
						uiState.controls[cfg.Flag or cfg.Name] = obj
						return obj
					end
					function tab:CreateKeybind(cfg)
						uiState.controls[cfg.Flag or cfg.Name] = cfg
						return cfg
					end
					return tab
				end,
			}
		end,
		Notify = function(_, cfg)
			table.insert(uiState.notifications, cfg)
		end,
		LoadConfiguration = function()
			uiState.loadedConfig = true
		end,
		Destroy = function()
			uiState.destroyed = true
		end,
	}

	local spawned = {}
	task = {
		spawn = function(fn)
			local co = coroutine.create(fn)
			table.insert(spawned, co)
			local ok, err = coroutine.resume(co)
			if not ok then error(err) end
		end,
		wait = function()
			coroutine.yield()
		end,
	}

	local function stepTasks(steps)
		for _ = 1, (steps or 1) do
			for i = #spawned, 1, -1 do
				local co = spawned[i]
				if coroutine.status(co) == "dead" then
					table.remove(spawned, i)
				else
					local ok, err = coroutine.resume(co)
					if not ok then error(err) end
					if coroutine.status(co) == "dead" then
						table.remove(spawned, i)
					end
				end
			end
		end
	end

	local firedPrompts = {}
	fireproximityprompt = function(p)
		table.insert(firedPrompts, p)
	end

	local clipboardData = nil
	setclipboard = function(str) clipboardData = str end

	game = {
		GetService = function(_, name)
			if name == "Players" then return playersSvc end
			if name == "Workspace" then return Workspace end
			if name == "VirtualUser" then return virtualUserSvc end
			if name == "CollectionService" then return collectionSvc end
			if name == "ReplicatedStorage" then return replicatedStorage end
			if name == "ProximityPromptService" then return proximitySvc end
			if name == "RunService" then return runSvc end
		end,
		HttpGet = function() return "RAYFIELD_SRC" end,
	}

	_G.loadstring = function(src)
		if src == "RAYFIELD_SRC" then
			return function() return RayfieldMock end
		end
		return load(src)
	end

	local chunk, err = loadfile(TARGET_SCRIPT)
	if not chunk then error("Load failed: " .. tostring(err)) end
	chunk()

	return {
		uiState = uiState,
		stepTasks = stepTasks,
		spawned = spawned,
		firedPrompts = firedPrompts,
		boxFuncInvokes = boxFuncInvokes,
		shopFunc = shopFunc,
		shopFuncInvokes = shopFuncInvokes,
		setShopFuncResult = function(v) shopFuncResult = v end,
		productsFolder = productsFolder,
		stationFolder = station,
		crankFires = crankFires,
		crankRemote = crankRemote,
		mainRemoteFires = mainRemoteFires,
		checkoutMinigameFires = checkoutMinigameFires,
		checkoutMinigameRemote = checkoutMinigameRemote,
		timePayoutFires = timePayoutFires,
		timePayoutRemote = timePayoutRemote,
		paycheckReceiptRemote = paycheckReceiptRemote,
		restockMinigameFires = restockMinigameFires,
		restockMinigameRemote = restockMinigameRemote,
		runSvc = runSvc,
		setServerTime = function(t) serverTime = t end,
		advanceClock = function(dt) fakeClock = fakeClock + dt end,
		vendorsFolder = vendorsFolder,
		thiefModel = thiefModel,
		customersFolder = customersFolder,
		realCheckout1 = realCheckout1,
		realCheckout2 = realCheckout2,
		realCheckout3 = realCheckout3,
		realItems1 = realItems1,
		realItems2 = realItems2,
		realItems3 = realItems3,
		getClipboard = function() return clipboardData end,
		getVirtualUserClicks = function() return virtualUserClicks end,
		char = char,
		hrp = hrp,
		hum = hum,
		localPlayer = localPlayer,
		proximitySvc = proximitySvc,
		fuelTanks = fuelTanks,
		toilet = toilet,
		pump1 = pump1,
		car1 = car1,
		bin1 = bin1,
		shelf1 = shelf1,
		valid1 = valid1,
		prompts = {
			refuel = pRefuel,
			finishFuel = pFinishFuel,
			repairPump = pRepairPump,
			cleaningKit = pCleaningKit,
			washWindshield = pWashWindshield,
			toilet = pToilet,
			emptyBin = pEmptyBin,
			throwTrash = pThrowTrash,
			pickUpBox = pPickUpBox,
			crank = pCrank,
			startScan1 = pStartScan1,
			startScan2 = pStartScan2,
			startScan3 = pStartScan3,
			stopThief = pStopThief,
			buyBloxBull = pBuyBloxBull,
		},
	}
end

-- TEST 1: UI Tabs & Cleaned Controls
local env = resetWorldAndRun()
assertEq(#env.uiState.tabs, 5, "5 tabs created")
assertTrue(env.uiState.windowOpts.ConfigurationSaving.Enabled, "ConfigSaving enabled")
assertTrue(env.uiState.loadedConfig, "LoadConfiguration called")
assertTrue(env.uiState.controls.AutoCashierToggle ~= nil, "AutoCashierToggle present")
assertTrue(env.uiState.controls.CheckoutIdleExitSlider ~= nil, "CheckoutIdleExitSlider present")
assertTrue(env.uiState.controls.AutoBuyLowStockToggle ~= nil, "AutoBuyLowStockToggle present")
assertTrue(env.uiState.controls.AutoBuyDiscountToggle ~= nil, "AutoBuyDiscountToggle present")
assertTrue(env.uiState.controls.AutoBuyPaymentDropdown ~= nil, "AutoBuyPaymentDropdown present")
assertTrue(env.uiState.controls.AutoBuyBillsBufferSlider ~= nil, "AutoBuyBillsBufferSlider present")
assertEq(env.uiState.controls.AutoCheckoutMinigameToggle, nil, "Legacy AutoCheckoutMinigameToggle removed")
assertEq(env.uiState.controls.ScanAllRegistersToggle, nil, "Legacy ScanAllRegistersToggle removed")
assertEq(env.uiState.controls.DelaySlider, nil, "Legacy DelaySlider removed")
assertEq(env.uiState.controls["Koordinat Kasir Aktif"], nil, "Legacy KasirPosParagraph removed")

-- TEST 2: AutoCashier Wait-For-Customer Guard (No Customer = Zero Teleport, Zero StartScanning)
env.uiState.controls.AutoCashierToggle:Set(true)
env.hrp.CFrame = CFrame.new(30, 3, 30) -- stand far away from registers
env.stepTasks(4)
assertEq(env.hrp.Position.X, 30, "Idle empty registers do NOT teleport player to checkout")
assertEq(#env.firedPrompts, 0, "Idle empty registers do NOT fire StartScanning")

-- Abandoned item should also NOT trigger checkout
local abItem = makeInstance("Part", "Water", env.realItems1)
abItem:SetAttribute("Abandoned", true)
abItem:SetAttribute("CustomerId", "Cust1")
env.stepTasks(3)
assertEq(env.hrp.Position.X, 30, "Abandoned item does NOT teleport player")
assertEq(#env.firedPrompts, 0, "Abandoned item does NOT fire StartScanning")
abItem:Destroy()

-- Item whose CustomerId is missing from Workspace.Misc.Customers should NOT trigger
local orphanItem = makeInstance("Part", "Water", env.realItems1)
orphanItem:SetAttribute("CustomerId", "GhostNPC")
env.stepTasks(3)
assertEq(env.hrp.Position.X, 30, "Orphan CustomerId does NOT teleport player")
assertEq(#env.firedPrompts, 0, "Orphan CustomerId does NOT fire StartScanning")
orphanItem:Destroy()

-- Item whose CustomerId is Stealing=true NPC should NOT trigger
env.thiefModel:SetAttribute("Stealing", true)
local thiefItem = makeInstance("Part", "Water", env.realItems1)
thiefItem:SetAttribute("CustomerId", "ThiefCustomer")
env.stepTasks(3)
assertEq(env.hrp.Position.X, 30, "Stealing CustomerId does NOT teleport player")
assertEq(#env.firedPrompts, 0, "Stealing CustomerId does NOT fire StartScanning")
thiefItem:Destroy()
env.thiefModel:SetAttribute("Stealing", false)

-- TEST 3: Valid Customer Waiting -> Teleport + StartScanning + Unified Auto-Hit
local validItem1 = makeInstance("Part", "Water", env.realItems1)
validItem1:SetAttribute("CustomerId", "Cust1")
env.hrp.CFrame = CFrame.new(30, 3, 30)
env.stepTasks(3)
assertEq(env.hrp.Position.X, 4, "Player teleports to Checkout_1 WorkPosition when customer waits")
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.startScan1, "StartScanning fired on Checkout_1")

env.checkoutMinigameRemote.OnClientEvent:Fire("Session", {
	Id = "sess-1",
	Register = env.realCheckout1,
	Bypass = false,
})
env.checkoutMinigameRemote.OnClientEvent:Fire("Cycle", {
	Id = "sess-1",
	Sequence = 1,
	HitStart = 1001.0,
	HitEnd = 1001.4,
})
env.setServerTime(1000.5)
env.runSvc.Heartbeat:Fire(0.016)
assertEq(#env.checkoutMinigameFires, 0, "No Attempt before HitStart/center")
env.setServerTime(1001.25)
env.runSvc.Heartbeat:Fire(0.016)
assertEq(#env.checkoutMinigameFires, 1, "Single AutoCashier toggle drives Minigame Attempt")
assertEq(env.checkoutMinigameFires[1].action, "Attempt", "Minigame action is Attempt")
env.setServerTime(1001.30)
env.runSvc.Heartbeat:Fire(0.016)
assertEq(#env.checkoutMinigameFires, 1, "No duplicate Attempt for same sequence")

env.checkoutMinigameRemote.OnClientEvent:Fire("Result", { Id = "sess-1", Sequence = 1, Hit = true })
assertTrue(string.find(env.uiState.controls["Status & Statistik"].Content, "Checkout: 1", 1, true) ~= nil, "Checkout counter incremented")

-- TEST 4: Anti-Cancel Mid-Scan (Empty Register.Items while scanning + Bypass + Result->Idle gap)
-- Enable AutoPump, AutoStopThief (active thief), AND Checkout_2 waiting customer simultaneously!
env.uiState.controls.AutoPumpToggle:Set(true)
env.uiState.controls.AutoStopThiefToggle:Set(true)
env.thiefModel:SetAttribute("Stealing", true)
local validItem2 = makeInstance("Part", "Bread", env.realItems2)
validItem2:SetAttribute("CustomerId", "Cust2")

-- Even with Register.Items emptied by server (moved to Misc.Debris) during Preparing/Pickup/Scan/Result->Idle,
-- StopScanning must NEVER fire until server explicitly fires "Idle"!
local beforeMidScanStops = #env.mainRemoteFires
validItem1:Destroy() -- Register.Items is now 0!

env.checkoutMinigameRemote.OnClientEvent:Fire("CheckoutVisual", { Id = "sess-1", Mode = "Preparing" })
env.advanceClock(3.0)
env.stepTasks(2)
assertEq(#env.mainRemoteFires, beforeMidScanStops, "Anti-cancel: CheckoutVisual Preparing blocks exit even with 0 items & pending work")

env.checkoutMinigameRemote.OnClientEvent:Fire("CheckoutVisual", { Id = "sess-1", Mode = "Pickup" })
env.advanceClock(3.0)
env.stepTasks(2)
assertEq(#env.mainRemoteFires, beforeMidScanStops, "Anti-cancel: CheckoutVisual Pickup blocks exit even with 0 items & pending work")

env.checkoutMinigameRemote.OnClientEvent:Fire("CheckoutVisual", { Id = "sess-1", Mode = "Scan" })
env.advanceClock(3.0)
env.stepTasks(2)
assertEq(#env.mainRemoteFires, beforeMidScanStops, "Anti-cancel: CheckoutVisual Scan (or Bypass) blocks exit even without Cycle")

-- Result arrives (CheckoutCycle=nil, items=0, server still awarding reward before firing Idle)
env.checkoutMinigameRemote.OnClientEvent:Fire("CheckoutVisual", { Id = "sess-1", Mode = "Idle" })
env.checkoutMinigameRemote.OnClientEvent:Fire("Result", { Id = "sess-1", Sequence = 2, Hit = true })
env.advanceClock(3.0)
env.stepTasks(2)
assertEq(#env.mainRemoteFires, beforeMidScanStops, "Anti-cancel: Result before official server Idle does NOT cancel scan")

-- TEST 5: Full Lock + Full Idle Exit Delay (1.5s) even when other tasks & StopThief wait, + Countdown Cancel
env.checkoutMinigameRemote.OnClientEvent:Fire("Idle", { Id = "sess-1" })
env.advanceClock(0.5)
env.stepTasks(1)
assertEq(#env.mainRemoteFires, beforeMidScanStops, "Full delay: StopScanning does NOT fire at 0.5s (< 1.5s) even with thief/other tasks waiting")

env.advanceClock(0.5) -- total 1.0s < 1.5s
env.stepTasks(1)
assertEq(#env.mainRemoteFires, beforeMidScanStops, "Full delay: StopScanning does NOT fire at 1.0s (< 1.5s)")

-- New item / new customer arrives on Checkout_1 at t=1.0s -> countdown must cancel!
local newItemDuringCountdown = makeInstance("Part", "Water", env.realItems1)
newItemDuringCountdown:SetAttribute("CustomerId", "Cust1")
env.stepTasks(1)
env.advanceClock(3.0)
env.stepTasks(2)
assertEq(#env.mainRemoteFires, beforeMidScanStops, "Countdown cancels cleanly when new item/scan arrives before 1.5s")

-- Item finishes and server fires official Idle again -> after full >= 1.5s, StopScanning fires
newItemDuringCountdown:Destroy()
env.checkoutMinigameRemote.OnClientEvent:Fire("Idle", { Id = "sess-1" })
env.advanceClock(1.6)
env.stepTasks(1)
assertEq(#env.mainRemoteFires, beforeMidScanStops + 1, "After official Idle + full 1.5s delay, StopScanning fires cleanly")
assertEq(env.mainRemoteFires[#env.mainRemoteFires].action, "StopScanning", "Action is StopScanning")
assertEq(env.mainRemoteFires[#env.mainRemoteFires].arg, "sess-1", "StopScanning arg is sess-1")

env.checkoutMinigameRemote.OnClientEvent:Fire("End", { Id = "sess-1" })
env.thiefModel:SetAttribute("Stealing", false)
env.uiState.controls.AutoPumpToggle:Set(false)
env.uiState.controls.AutoStopThiefToggle:Set(false)
validItem2:Destroy()

-- Free standby check (no forced teleport back to register)
env.hrp.CFrame = CFrame.new(15, 3, 15)
env.stepTasks(2)
assertEq(env.hrp.Position.X, 15, "Player remains free at last position when kasir empty (no forced standby teleport)")

-- TEST 6: Safe Exit on Toggle OFF / Pause G + Manual Session Protection
env.advanceClock(2.0)
local validItem1c = makeInstance("Part", "Water", env.realItems1)
validItem1c:SetAttribute("CustomerId", "Cust1")
env.stepTasks(3)
env.checkoutMinigameRemote.OnClientEvent:Fire("Session", { Id = "sess-3", Register = env.realCheckout1, Bypass = false })
local stopsBeforeToggleOff = #env.mainRemoteFires
env.uiState.controls.AutoCashierToggle:Set(false)
assertEq(#env.mainRemoteFires, stopsBeforeToggleOff + 1, "Turning AutoCashier OFF fires StopScanning")
assertEq(env.mainRemoteFires[#env.mainRemoteFires].arg, "sess-3", "Toggle OFF stops sess-3")
env.checkoutMinigameRemote.OnClientEvent:Fire("End", { Id = "sess-3" })

-- Manual session opened while AutoCashier is OFF must NOT be interrupted or auto-hit
env.checkoutMinigameRemote.OnClientEvent:Fire("Session", { Id = "manual-1", Register = env.realCheckout1, Bypass = false })
env.checkoutMinigameRemote.OnClientEvent:Fire("Cycle", { Id = "manual-1", Sequence = 1, HitStart = 1002.0, HitEnd = 1002.4 })
local attemptsBeforeManual = #env.checkoutMinigameFires
local stopsBeforeManual = #env.mainRemoteFires
env.setServerTime(1002.25)
env.runSvc.Heartbeat:Fire(0.016)
assertEq(#env.checkoutMinigameFires, attemptsBeforeManual, "Manual session NOT auto-hit when AutoCashier OFF")
env.checkoutMinigameRemote.OnClientEvent:Fire("Idle", { Id = "manual-1" })
env.advanceClock(10.0)
env.stepTasks(2)
assertEq(#env.mainRemoteFires, stopsBeforeManual, "Manual session NOT auto-stopped when AutoCashier OFF")
env.checkoutMinigameRemote.OnClientEvent:Fire("End", { Id = "manual-1" })
validItem1c:Destroy()

-- Pause G exits active auto-managed session
env.advanceClock(2.0)
env.uiState.controls.AutoCashierToggle:Set(true)
local validItem1d = makeInstance("Part", "Water", env.realItems1)
validItem1d:SetAttribute("CustomerId", "Cust1")
env.stepTasks(3)
env.checkoutMinigameRemote.OnClientEvent:Fire("Session", { Id = "sess-pause", Register = env.realCheckout1, Bypass = false })
local stopsBeforePause = #env.mainRemoteFires
env.uiState.controls.PauseAllKeybind.Callback()
assertEq(#env.mainRemoteFires, stopsBeforePause + 1, "Pause G stops active auto checkout session")
assertEq(env.mainRemoteFires[#env.mainRemoteFires].arg, "sess-pause", "Pause G stops sess-pause")
env.checkoutMinigameRemote.OnClientEvent:Fire("End", { Id = "sess-pause" })
env.uiState.controls.PauseAllKeybind.Callback() -- unpause
validItem1d:Destroy()

-- TEST 7: AutoTeleport = false respects range on far Checkout_3 (50, 3, 50)
env.advanceClock(2.0)
local validItem3 = makeInstance("Part", "Chips", env.realItems3)
validItem3:SetAttribute("CustomerId", "Cust3")
env.hrp.CFrame = CFrame.new(0, 3, 0)
env.uiState.controls.AutoTeleportToggle:Set(false)
local beforeOutRange = #env.firedPrompts
env.stepTasks(3)
assertEq(env.hrp.Position.X, 0, "AutoTeleport=false keeps player at X=0")
assertEq(#env.firedPrompts, beforeOutRange, "AutoTeleport=false skips far Checkout_3")
env.uiState.controls.AutoTeleportToggle:Set(true)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.startScan3, "AutoTeleport=true teleports and scans Checkout_3")
validItem3:Destroy()
env.uiState.controls.AutoCashierToggle:Set(false)

-- TEST 8: Instant ProximityPrompt (existing + dynamic + restore)
env.uiState.controls.PromptToggle:Set(true)
assertEq(env.prompts.startScan1.HoldDuration, 0, "startScan1 HoldDuration zeroed")
assertEq(env.prompts.refuel.HoldDuration, 0, "refuel HoldDuration zeroed")
local dynamicPart = makeInstance("Part", "DynamicStain", Workspace)
local dynamicPrompt = makeInstance("ProximityPrompt", "Clean", nil)
dynamicPrompt.ObjectText = "Mud Pile"
dynamicPrompt.HoldDuration = 2.5
dynamicPrompt.Parent = dynamicPart
table.insert(dynamicPart.Children, dynamicPrompt)
Workspace.DescendantAdded:Fire(dynamicPrompt)
assertEq(dynamicPrompt.HoldDuration, 0, "newly added prompt zeroed immediately")
env.uiState.controls.PromptToggle:Set(false)
assertEq(env.prompts.startScan1.HoldDuration, 1.2, "startScan1 HoldDuration restored")
assertEq(env.prompts.refuel.HoldDuration, 1.0, "refuel HoldDuration restored")
assertEq(dynamicPrompt.HoldDuration, 2.5, "dynamic prompt HoldDuration restored")
dynamicPart:Destroy()

-- TEST 9: TaskLock, Anchored & ProximityPromptService Guards
env.advanceClock(2.0)
local guardItem = makeInstance("Part", "Water", env.realItems1)
guardItem:SetAttribute("CustomerId", "Cust1")
env.uiState.controls.AutoCashierToggle:Set(true)
env.localPlayer:SetAttribute("TaskLock", "RefuelingCar")
local beforeBusy = #env.firedPrompts
env.stepTasks(3)
assertEq(#env.firedPrompts, beforeBusy, "TaskLock=RefuelingCar prevents prompt fire")
env.localPlayer:SetAttribute("TaskLock", nil)
env.hrp.Anchored = true
env.stepTasks(3)
assertEq(#env.firedPrompts, beforeBusy, "Anchored=true prevents prompt fire")
env.hrp.Anchored = false
env.proximitySvc.Enabled = false
env.stepTasks(3)
assertEq(#env.firedPrompts, beforeBusy, "ProximityPromptService.Enabled=false prevents prompt fire")
env.proximitySvc.Enabled = true
guardItem:Destroy()
env.uiState.controls.AutoCashierToggle:Set(false)

-- TEST 10: Real FuelHandler (FinishFuel > Refuel, FuelTanks guard, RepairPump, Windshield)
env.uiState.controls.AutoPumpToggle:Set(true)
env.car1:SetAttribute("AwaitingFuelFinish", true)
env.prompts.finishFuel.Enabled = true
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.finishFuel, "FinishFuel runs before Refuel")
env.car1:SetAttribute("AwaitingFuelFinish", false)
env.prompts.finishFuel.Enabled = false

env.fuelTanks:SetAttribute("Gasoline87", 2)
local beforeLowFuel = #env.firedPrompts
env.stepTasks(3)
assertEq(#env.firedPrompts, beforeLowFuel, "Refuel skipped when FuelTanks insufficient")

env.fuelTanks:SetAttribute("Gasoline87", 100)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.refuel, "Refuel fires when fuel sufficient")
env.car1:SetAttribute("IsRefueld", true)
env.prompts.refuel.Enabled = false
env.uiState.controls.AutoPumpToggle:Set(false)

env.uiState.controls.AutoRepairPumpToggle:Set(true)
env.pump1:SetAttribute("Broken", true)
env.prompts.repairPump.Enabled = true
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.repairPump, "RepairPump fires when pump broken")
env.pump1:SetAttribute("Broken", false)
env.prompts.repairPump.Enabled = false
env.uiState.controls.AutoRepairPumpToggle:Set(false)

env.uiState.controls.AutoWindshieldToggle:Set(true)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.cleaningKit, "CleaningKit equipped before CleanWindshield")
env.char:SetAttribute("GotWindshieldCleaningKit", true)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.washWindshield, "CleanWindshield fires after kit equipped")
env.car1:SetAttribute("WindshieldWashed", true)
env.prompts.washWindshield.Enabled = false
env.uiState.controls.AutoWindshieldToggle:Set(false)

-- TEST 11: JanitorHandler & DeliveryAndHandling 2-Step Restock
env.uiState.controls.AutoCleanToggle:Set(true)
env.toilet:SetAttribute("InUse", true)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.emptyBin, "Toilet InUse skipped; TrashBin emptied")
env.bin1:SetAttribute("State", 0)
env.prompts.emptyBin.Enabled = false
env.char:SetAttribute("CarryingTrash", true)
env.char:SetAttribute("CarryingTrash_Amount", 1)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.throwTrash, "CarryingTrash disposes into Dumpster")
env.char:SetAttribute("CarryingTrash", false)
env.char:SetAttribute("CarryingTrash_Amount", 0)
env.toilet:SetAttribute("InUse", false)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.toilet, "Toilet cleaned when not InUse")
env.prompts.toilet.Enabled = false
env.uiState.controls.AutoCleanToggle:Set(false)

env.uiState.controls.AutoRestockToggle:Set(true)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.pickUpBox, "Restock Stage 1 picks up StorageBox")
local restockBox = makeInstance("Accessory", "RestockBox", env.char)
restockBox:SetAttribute("Content", "Cola")
restockBox:SetAttribute("Amount", 8)
env.localPlayer:SetAttribute("TaskLock", "HoldingBox")
env.stepTasks(3)
assertEq(#env.boxFuncInvokes, 1, "Restock Stage 2 invokes BoxFunc")
assertEq(env.boxFuncInvokes[1].action, "PlaceAtShelf", "BoxFunc action is PlaceAtShelf")
assertEq(env.valid1:GetAttribute("Amount"), 10, "Shelf restocked to Max=10")
env.uiState.controls.AutoRestockToggle:Set(false)

-- TEST 12: Crank Generator + AutoStopThief + AutoBuyBloxBull
env.uiState.controls.AutoCrankMinigameToggle:Set(true)
env.uiState.controls.AutoStartCrankToggle:Set(true)
env.uiState.controls.CrankThresholdSlider:Set(50)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.crank, "AutoStartCrank triggers CrankPrompt")

env.crankRemote.OnClientEvent:Fire("Open", { Id = 777, Protocol = 4 })
env.uiState.controls.AutoCashierToggle:Set(true)
local crankGuardItem = makeInstance("Part", "Water", env.realItems1)
crankGuardItem:SetAttribute("CustomerId", "Cust1")
local beforeCrankBusy = #env.firedPrompts
env.stepTasks(2)
assertEq(#env.firedPrompts, beforeCrankBusy, "Active Crank session pauses AutoCashier")
crankGuardItem:Destroy()
env.uiState.controls.AutoCashierToggle:Set(false)

env.crankRemote.OnClientEvent:Fire("Started", {
	Id = 777, Protocol = 4, Cycle = 1, CycleStart = 1000, Duration = 2.0, TargetAngle = 180,
	Config = { SkillWindowDegrees = 30 },
})
env.setServerTime(1001.0)
env.runSvc.Heartbeat:Fire(0.016)
assertEq(#env.crankFires, 1, "Crank Tap fires in green zone")
env.crankRemote.OnClientEvent:Fire("Stopped", { Id = 777, Reason = "Stopped" })
env.uiState.controls.AutoStartCrankToggle:Set(false)

-- AutoStopThief
env.uiState.controls.AutoStopThiefToggle:Set(true)
env.thiefModel:SetAttribute("Stealing", true)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.stopThief, "AutoStopThief catches thief")
env.thiefModel:SetAttribute("Stealing", false)
env.uiState.controls.AutoStopThiefToggle:Set(false)

-- AutoBuyBloxBull
env.uiState.controls.AutoBloxBullToggle:Set(true)
env.uiState.controls.BloxBullStaminaSlider:Set(30)
env.localPlayer:SetAttribute("Stamina", 15)
env.vendorsFolder:SetAttribute("Available", 3)
env.stepTasks(3)
assertEq(env.firedPrompts[#env.firedPrompts], env.prompts.buyBloxBull, "BloxBull triggers when stamina low & stock available")
env.uiState.controls.AutoBloxBullToggle:Set(false)

-- TEST 13: ESP Cap <= 25, Keybinds F & G, Anti-AFK, Debug Scanner, Full Cleanup
-- Add waiting customer at Checkout_1 to ensure real Checkout ESP appears too
local espItem = makeInstance("Part", "Water", env.realItems1)
espItem:SetAttribute("CustomerId", "Cust1")
for i = 1, 35 do
	local p = makeInstance("Part", "ExtraTrash" .. i, Workspace)
	p.Position = Vector3.new(i * 2, 3, 10)
	local pr = makeInstance("ProximityPrompt", "Clean", p)
	pr.ObjectText = "Dirt Stain"
end
env.uiState.controls.EspMasterToggle:Set(true)
local activeHlCount = 0
for _, hl in ipairs(createdHighlights) do
	if hl.Parent ~= nil then activeHlCount = activeHlCount + 1 end
end
assertEq(activeHlCount, 25, "ESP capped at exactly 25 highlights")
env.uiState.controls.EspMasterToggle:Set(false)
local afterOffCount = 0
for _, hl in ipairs(createdHighlights) do
	if hl.Parent ~= nil then afterOffCount = afterOffCount + 1 end
end
assertEq(afterOffCount, 0, "ESP clears all highlights when OFF")

env.uiState.controls.AutoCashierKeybind.Callback()
assertEq(env.uiState.controls.AutoCashierToggle.Value, true, "Keybind F turns AutoCashier ON")
env.uiState.controls.AutoCashierKeybind.Callback()
assertEq(env.uiState.controls.AutoCashierToggle.Value, false, "Keybind F turns AutoCashier OFF")

env.localPlayer.Idled:Fire()
assertEq(env.getVirtualUserClicks(), 1, "Anti-AFK triggers when enabled")
env.uiState.controls.AntiAfkToggle:Set(false)
env.localPlayer.Idled:Fire()
assertEq(env.getVirtualUserClicks(), 1, "Anti-AFK skips when disabled")

env.uiState.controls["Scan Semua ProximityPrompt Aktif"].Callback()
assertTrue(env.getClipboard() ~= nil and string.find(env.getClipboard(), "DETAIL", 1, true) ~= nil, "Debug Scanner populates clipboard")

-- Active auto checkout session must also auto-stop on Delete GUI cleanup
env.advanceClock(2.0)
env.uiState.controls.AutoCashierToggle:Set(true)
env.stepTasks(3)
env.checkoutMinigameRemote.OnClientEvent:Fire("Session", { Id = "sess-clean", Register = env.realCheckout1, Bypass = false })
local stopsBeforeCleanup = #env.mainRemoteFires
env.uiState.controls.PromptToggle:Set(true)
env.uiState.controls.SpeedSlider:Set(80)
env.uiState.controls["Delete GUI (Full Cleanup)"].Callback()

assertEq(#env.mainRemoteFires, stopsBeforeCleanup + 1, "Delete GUI stops active auto checkout session")
assertEq(env.mainRemoteFires[#env.mainRemoteFires].arg, "sess-clean", "Delete GUI stops sess-clean")
assertTrue(env.uiState.destroyed, "Rayfield destroyed")
assertEq(env.hum.WalkSpeed, 16, "WalkSpeed reset to 16")
assertEq(env.prompts.startScan1.HoldDuration, 1.2, "Prompts restored on cleanup")
assertEq(Workspace.DescendantAdded.CountConnected(), 0, "DescendantAdded disconnected")
assertEq(Workspace.DescendantRemoving.CountConnected(), 0, "DescendantRemoving disconnected")
assertEq(env.runSvc.Heartbeat.CountConnected(), 0, "RunService.Heartbeat disconnected")
assertEq(env.crankRemote.OnClientEvent.CountConnected(), 0, "CrankGenerator.OnClientEvent disconnected")
assertEq(env.checkoutMinigameRemote.OnClientEvent.CountConnected(), 0, "CheckoutMinigameRemote.OnClientEvent disconnected")
assertEq(env.timePayoutRemote.OnClientEvent.CountConnected(), 0, "TimePayout.Event.OnClientEvent disconnected")
assertEq(env.paycheckReceiptRemote.OnClientEvent.CountConnected(), 0, "Paycheck.Event.OnClientEvent disconnected")
assertEq(env.restockMinigameRemote.OnClientEvent.CountConnected(), 0, "DeliveryAndHandling.MinigameRemote disconnected")
assertEq(env.localPlayer.Idled.CountConnected(), 0, "Idled disconnected")
assertEq(env.localPlayer.CharacterAdded.CountConnected(), 0, "CharacterAdded disconnected")
env.stepTasks(1)
assertEq(#env.spawned, 0, "All background loops exited cleanly")

-- TEST 14: Urgent BloxBull Preemption (Drops Checkout, Crank, Trash, StopThief & All Station Tasks)
local envBB = resetWorldAndRun()
envBB.uiState.controls.AutoCashierToggle:Set(true)
envBB.uiState.controls.AutoBloxBullToggle:Set(true)
envBB.uiState.controls.BloxBullStaminaSlider:Set(30)
envBB.uiState.controls.AutoStopThiefToggle:Set(true)
envBB.uiState.controls.AutoPumpToggle:Set(true)

-- 14a: Mid-scan Checkout interrupted when Stamina <= 30 and Vendors.Available > 0
local bbItem1 = makeInstance("Part", "Water", envBB.realItems1)
bbItem1:SetAttribute("CustomerId", "Cust1")
envBB.stepTasks(3)
assertEq(envBB.firedPrompts[#envBB.firedPrompts], envBB.prompts.startScan1, "TEST 14a enters Checkout_1")
envBB.checkoutMinigameRemote.OnClientEvent:Fire("Session", { Id = "sess-bb", Register = envBB.realCheckout1, Bypass = false })
envBB.checkoutMinigameRemote.OnClientEvent:Fire("CheckoutVisual", { Id = "sess-bb", Mode = "Scan" })
envBB.checkoutMinigameRemote.OnClientEvent:Fire("Cycle", { Id = "sess-bb", Sequence = 1, HitStart = 1001, HitEnd = 1002 })

-- Stamina 80: StopScanning must NOT fire
envBB.localPlayer:SetAttribute("Stamina", 80)
local bbStopsBefore = #envBB.mainRemoteFires
envBB.stepTasks(2)
assertEq(#envBB.mainRemoteFires, bbStopsBefore, "Stamina 80 does NOT interrupt checkout")

-- Stamina 20, Vendors.Available = 0: StopScanning must NOT fire (out of stock!)
envBB.localPlayer:SetAttribute("Stamina", 20)
envBB.vendorsFolder:SetAttribute("Available", 0)
envBB.stepTasks(2)
assertEq(#envBB.mainRemoteFires, bbStopsBefore, "Vendors.Available=0 does NOT interrupt checkout")

-- Vendors.Available = 3: StopScanning fires IMMEDIATELY mid-scan!
envBB.vendorsFolder:SetAttribute("Available", 3)
envBB.stepTasks(1)
assertEq(#envBB.mainRemoteFires, bbStopsBefore + 1, "Urgent BloxBull stops active checkout mid-scan")
assertEq(envBB.mainRemoteFires[#envBB.mainRemoteFires].action, "StopScanning", "Action is StopScanning")
assertEq(envBB.mainRemoteFires[#envBB.mainRemoteFires].arg, "sess-bb", "Stops sess-bb")

-- After checkout End, even with thief & customer waiting, BloxBull runs FIRST!
envBB.checkoutMinigameRemote.OnClientEvent:Fire("End", { Id = "sess-bb" })
envBB.thiefModel:SetAttribute("Stealing", true)
envBB.stepTasks(3)
assertEq(envBB.firedPrompts[#envBB.firedPrompts], envBB.prompts.buyBloxBull, "BloxBull preempts StopThief, Checkout & Pump")

-- 14b: Active Crank session interrupted when Stamina drops below threshold
envBB.advanceClock(10.0) -- clear BloxBullCooldown
envBB.localPlayer:SetAttribute("Stamina", 80)
envBB.crankRemote.OnClientEvent:Fire("Open", { Id = 888, Protocol = 4 })
envBB.localPlayer:SetAttribute("Stamina", 15)
local crankBeforeStop = #envBB.crankFires
envBB.stepTasks(2)
assertEq(#envBB.crankFires, crankBeforeStop + 1, "Urgent BloxBull stops active Crank session")
assertEq(envBB.crankFires[#envBB.crankFires].action, "Stop", "Crank action is Stop")
assertEq(envBB.crankFires[#envBB.crankFires].id, 888, "Crank session 888 stopped")
envBB.crankRemote.OnClientEvent:Fire("Stopped", { Id = 888, Reason = "Stopped" })
envBB.stepTasks(3)
assertEq(envBB.firedPrompts[#envBB.firedPrompts], envBB.prompts.buyBloxBull, "BloxBull runs right after Crank stopped")

-- 14c: Carrying 1 trash bag + 2nd TrashBin & Thief waiting -> skips 2nd bin & thief, dumps to Dumpster then drinks BloxBull
envBB.advanceClock(10.0)
envBB.localPlayer:SetAttribute("Stamina", 15)
envBB.uiState.controls.AutoCleanToggle:Set(true)
envBB.char:SetAttribute("CarryingTrash", true)
envBB.char:SetAttribute("CarryingTrash_Amount", 1)
envBB.stepTasks(3)
assertEq(envBB.firedPrompts[#envBB.firedPrompts], envBB.prompts.throwTrash, "Urgent BloxBull skips 2nd TrashBin & Thief, dumps directly to Dumpster")
envBB.char:SetAttribute("CarryingTrash", false)
envBB.char:SetAttribute("CarryingTrash_Amount", 0)
envBB.stepTasks(3)
assertEq(envBB.firedPrompts[#envBB.firedPrompts], envBB.prompts.buyBloxBull, "BloxBull runs immediately after hands freed")

bbItem1:Destroy()
envBB.uiState.controls["Delete GUI (Full Cleanup)"].Callback()
envBB.stepTasks(3)
assertEq(#envBB.spawned, 0, "envBB background loops exited cleanly")

-- TEST 15: Auto Claim Paycheck (TimePayout + Paycheck Receipt Integration)
local envPC = resetWorldAndRun()
assertTrue(envPC.uiState.controls.AutoClaimPaycheckToggle ~= nil, "AutoClaimPaycheckToggle present")
envPC.uiState.controls.AutoClaimPaycheckToggle:Set(true)

-- 15a: Ineligible player must NOT Sync or Claim
envPC.localPlayer:SetAttribute("TimePayout_Eligible", false)
envPC.localPlayer:SetAttribute("TimePayout_Ready", true)
envPC.localPlayer:SetAttribute("TimePayout_Token", "pay-inelig")
envPC.stepTasks(2)
assertEq(#envPC.timePayoutFires, 0, "Ineligible player does not Sync or Claim")

-- 15b: Eligible & Ready without Token triggers Sync
envPC.localPlayer:SetAttribute("TimePayout_Eligible", true)
envPC.localPlayer:SetAttribute("TimePayout_Token", "")
envPC.stepTasks(1)
assertEq(#envPC.timePayoutFires, 1, "Ready without token triggers Sync")
assertEq(envPC.timePayoutFires[1].action, "Sync", "Action is Sync")

-- 15c: Passive Claim works smoothly even while Checkout session is active (without cancelling Checkout)
envPC.checkoutMinigameRemote.OnClientEvent:Fire("Session", { Id = "sess-pc", Register = envPC.realCheckout1, Bypass = false })
envPC.localPlayer:SetAttribute("TimePayout_Token", "pay-1")
local stopsBeforePC = #envPC.mainRemoteFires
envPC.stepTasks(1)
assertEq(#envPC.timePayoutFires, 2, "Claim fires even while busy in Checkout session")
assertEq(envPC.timePayoutFires[2].action, "Claim", "Action is Claim")
assertEq(envPC.timePayoutFires[2].token, "pay-1", "Claim token is pay-1")
assertEq(#envPC.mainRemoteFires, stopsBeforePC, "Passive Paycheck claim does NOT cancel Checkout")

envPC.timePayoutRemote.OnClientEvent:Fire("ClaimResult", { Token = "pay-1", Ok = true })
assertTrue(string.find(envPC.uiState.controls["Status & Statistik"].Content, "Paycheck: 1", 1, true) ~= nil, "Paycheck counter incremented to 1")
envPC.advanceClock(1.0)
envPC.stepTasks(1)
assertEq(#envPC.timePayoutFires, 2, "Already claimed pay-1 is NOT re-claimed")
envPC.checkoutMinigameRemote.OnClientEvent:Fire("End", { Id = "sess-pc" })
envPC.localPlayer:SetAttribute("TimePayout_Ready", false)
envPC.localPlayer:SetAttribute("TimePayout_Token", nil)

-- 15d: Stacked Playtime receipts from Paycheck.Event; ignore Daily Wage & non-Playtime receipts
envPC.paycheckReceiptRemote.OnClientEvent:Fire({ Id = "dw-1", ClaimType = "Playtime", Reason = "Daily Wage", Amount = 50 })
envPC.paycheckReceiptRemote.OnClientEvent:Fire({ Id = "bonus-1", ClaimType = "Bonus", Reason = "Tip", Amount = 25 })
envPC.paycheckReceiptRemote.OnClientEvent:Fire({ Id = "pay-2", ClaimType = "Playtime", Reason = "Paycheck", Amount = 100 })
envPC.paycheckReceiptRemote.OnClientEvent:Fire({ Id = "pay-3", ClaimType = "Playtime", Reason = "Paycheck", Amount = 100 })

envPC.advanceClock(0.5)
envPC.stepTasks(1)
assertEq(#envPC.timePayoutFires, 3, "First stacked Playtime receipt claimed")
assertEq(envPC.timePayoutFires[3].token, "pay-2", "Claims pay-2 (ignoring Daily Wage and Bonus)")
envPC.timePayoutRemote.OnClientEvent:Fire("ClaimResult", { Token = "pay-2", Ok = true })

envPC.advanceClock(0.5)
envPC.stepTasks(1)
assertEq(#envPC.timePayoutFires, 4, "Second stacked Playtime receipt claimed")
assertEq(envPC.timePayoutFires[4].token, "pay-3", "Claims pay-3")
envPC.timePayoutRemote.OnClientEvent:Fire("ClaimResult", { Token = "pay-3", Ok = true })
assertTrue(string.find(envPC.uiState.controls["Status & Statistik"].Content, "Paycheck: 3", 1, true) ~= nil, "Paycheck counter incremented to 3")

-- 15e: Failure backoff (5s) + Full Cleanup disconnects Paycheck remotes
envPC.paycheckReceiptRemote.OnClientEvent:Fire({ Id = "pay-fail", ClaimType = "Playtime", Reason = "Paycheck", Amount = 100 })
envPC.advanceClock(0.5)
envPC.stepTasks(1)
assertEq(#envPC.timePayoutFires, 5, "Attempts pay-fail")
envPC.timePayoutRemote.OnClientEvent:Fire("ClaimResult", { Token = "pay-fail", Ok = false, Error = "Not ready" })

envPC.advanceClock(1.0) -- < 5s backoff
envPC.stepTasks(1)
assertEq(#envPC.timePayoutFires, 5, "Respects 5s failure backoff before retrying")

envPC.advanceClock(4.5) -- total 5.5s >= 5s
envPC.stepTasks(1)
assertEq(#envPC.timePayoutFires, 6, "Retries pay-fail after backoff expires")
assertEq(envPC.timePayoutFires[6].token, "pay-fail", "Retries token pay-fail")

envPC.uiState.controls["Delete GUI (Full Cleanup)"].Callback()
assertEq(envPC.timePayoutRemote.OnClientEvent.CountConnected(), 0, "envPC TimePayout disconnected")
assertEq(envPC.paycheckReceiptRemote.OnClientEvent.CountConnected(), 0, "envPC Paycheck disconnected")
envPC.stepTasks(1)
assertEq(#envPC.spawned, 0, "envPC background loops exited cleanly")

-- TEST 16: Auto Restock Minigame (1 Toggle + Auto Gamepass Bypass Detection)
local envRM = resetWorldAndRun()
assertEq(envRM.uiState.controls.AutoRestockMinigameToggle, nil, "No separate Restock Minigame toggle (uses 1 AutoRestockToggle)")

-- 16a: Player WITH Gamepass (Bypass = true) -> auto-QTE stays OFF (0 Attempts fired)
envRM.uiState.controls.AutoRestockToggle:Set(true)
envRM.restockMinigameRemote.OnClientEvent:Fire("Session", { Id = "rs-gp", Bypass = true })
envRM.restockMinigameRemote.OnClientEvent:Fire("Cycle", {
	Id = "rs-gp", Sequence = 1, StartTime = 1000.0, HitStart = 1001.0, HitEnd = 1001.4, TargetTime = 1001.2, Deadline = 1001.8,
})
envRM.setServerTime(1001.2)
envRM.runSvc.Heartbeat:Fire(0.016)
assertEq(#envRM.restockMinigameFires, 0, "Bypass=true (has gamepass) disables auto-QTE Attempt")
envRM.restockMinigameRemote.OnClientEvent:Fire("End", { Id = "rs-gp" })

-- 16b: Player WITHOUT Gamepass (Bypass = false) + Multi-Item Conveyor + InputRecovery
envRM.restockMinigameRemote.OnClientEvent:Fire("Session", { Id = "rs-nogp", Bypass = false })
envRM.restockMinigameRemote.OnClientEvent:Fire("Cycle", {
	Id = "rs-nogp", Sequence = 1, StartTime = 1000.0, HitStart = 1001.0, HitEnd = 1001.4, TargetTime = 1001.2, Deadline = 1001.8,
})
envRM.restockMinigameRemote.OnClientEvent:Fire("Cycle", {
	Id = "rs-nogp", Sequence = 2, StartTime = 1000.6, HitStart = 1001.6, HitEnd = 1002.0, TargetTime = 1001.8, Deadline = 1002.4,
})

envRM.setServerTime(1000.5)
envRM.runSvc.Heartbeat:Fire(0.016)
assertEq(#envRM.restockMinigameFires, 0, "No Attempt before HitStart/TargetTime")

-- InputRecovery blocks Attempt until EndTime = 1001.3
envRM.restockMinigameRemote.OnClientEvent:Fire("InputRecovery", { Id = "rs-nogp", Stamp = 1001.0, EndTime = 1001.3 })
envRM.setServerTime(1001.2)
envRM.runSvc.Heartbeat:Fire(0.016)
assertEq(#envRM.restockMinigameFires, 0, "InputRecovery blocks Attempt before EndTime")

envRM.setServerTime(1001.35)
envRM.runSvc.Heartbeat:Fire(0.016)
assertEq(#envRM.restockMinigameFires, 1, "Attempt fires for Sequence 1 once recovery ends")
assertEq(envRM.restockMinigameFires[1].action, "Attempt", "Action is Attempt")
assertEq(envRM.restockMinigameFires[1].id, "rs-nogp", "Session id matches")
assertEq(envRM.restockMinigameFires[1].seq, 1, "Sequence 1 matches")

-- No duplicate Attempt for Sequence 1
envRM.setServerTime(1001.38)
envRM.runSvc.Heartbeat:Fire(0.016)
assertEq(#envRM.restockMinigameFires, 1, "No duplicate Attempt for Sequence 1")

envRM.restockMinigameRemote.OnClientEvent:Fire("Result", { Id = "rs-nogp", Sequence = 1, Hit = true, Placed = 2, Total = 6 })

-- Sequence 2 hits on TargetTime = 1001.8
envRM.setServerTime(1001.8)
envRM.runSvc.Heartbeat:Fire(0.016)
assertEq(#envRM.restockMinigameFires, 2, "Attempt fires for Sequence 2 on conveyor")
assertEq(envRM.restockMinigameFires[2].seq, 2, "Sequence 2 matches")
envRM.restockMinigameRemote.OnClientEvent:Fire("Recovery", { Id = "rs-nogp", Sequence = 2, NextMultiplier = 1 })

-- 16c: Urgent BloxBull Preemption interrupts Restock Minigame via Heartbeat
envRM.uiState.controls.AutoBloxBullToggle:Set(true)
envRM.uiState.controls.BloxBullStaminaSlider:Set(30)
envRM.vendorsFolder:SetAttribute("Available", 3)
envRM.localPlayer:SetAttribute("Stamina", 15)
envRM.runSvc.Heartbeat:Fire(0.016)
assertEq(#envRM.restockMinigameFires, 3, "Urgent BloxBull stops active Restock Minigame via Heartbeat")
assertEq(envRM.restockMinigameFires[3].action, "Stop", "Restock action is Stop")
assertEq(envRM.restockMinigameFires[3].id, "rs-nogp", "Stops rs-nogp")
envRM.restockMinigameRemote.OnClientEvent:Fire("End", { Id = "rs-nogp" })
envRM.localPlayer:SetAttribute("Stamina", 80)
envRM.uiState.controls.AutoBloxBullToggle:Set(false)

-- 16d: Toggle OFF stops session, Manual restock session protected when OFF, Full Cleanup stops & disconnects
envRM.advanceClock(2.0)
envRM.restockMinigameRemote.OnClientEvent:Fire("Session", { Id = "rs-off", Bypass = false })
local firesBeforeOff = #envRM.restockMinigameFires
envRM.uiState.controls.AutoRestockToggle:Set(false)
assertEq(#envRM.restockMinigameFires, firesBeforeOff + 1, "Turning AutoRestock OFF stops active Restock Minigame")
assertEq(envRM.restockMinigameFires[#envRM.restockMinigameFires].action, "Stop", "Action is Stop")
assertEq(envRM.restockMinigameFires[#envRM.restockMinigameFires].id, "rs-off", "Stops rs-off")
envRM.restockMinigameRemote.OnClientEvent:Fire("End", { Id = "rs-off" })

-- Manual restock session while AutoRestock == false must NOT be auto-hit or stopped
envRM.restockMinigameRemote.OnClientEvent:Fire("Session", { Id = "rs-manual", Bypass = false })
envRM.restockMinigameRemote.OnClientEvent:Fire("Cycle", {
	Id = "rs-manual", Sequence = 1, StartTime = 1004.0, HitStart = 1005.0, HitEnd = 1005.4, TargetTime = 1005.2, Deadline = 1005.8,
})
local firesBeforeManual = #envRM.restockMinigameFires
envRM.setServerTime(1005.2)
envRM.runSvc.Heartbeat:Fire(0.016)
assertEq(#envRM.restockMinigameFires, firesBeforeManual, "Manual restock session NOT auto-hit when AutoRestock OFF")
envRM.restockMinigameRemote.OnClientEvent:Fire("End", { Id = "rs-manual" })

-- Full Cleanup stops auto restock session and disconnects remote
envRM.advanceClock(2.0)
envRM.uiState.controls.AutoRestockToggle:Set(true)
envRM.restockMinigameRemote.OnClientEvent:Fire("Session", { Id = "rs-clean", Bypass = false })
local firesBeforeClean = #envRM.restockMinigameFires
envRM.uiState.controls["Delete GUI (Full Cleanup)"].Callback()
assertEq(#envRM.restockMinigameFires, firesBeforeClean + 1, "Delete GUI stops active auto restock session")
assertEq(envRM.restockMinigameFires[#envRM.restockMinigameFires].id, "rs-clean", "Stops rs-clean")
assertEq(envRM.restockMinigameRemote.OnClientEvent.CountConnected(), 0, "envRM RestockMinigameRemote disconnected")
envRM.stepTasks(3)
assertEq(#envRM.spawned, 0, "envRM background loops exited cleanly")

-- TEST 17: Budget-Aware Auto Buy Stock, Diskon, Bills & Shift Profit
local function addShopProduct(parent, name, category, unlocked, cap, stored, incoming, discount)
	local p = makeInstance("Folder", name, parent)
	p:SetAttribute("Category", category)
	p:SetAttribute("Unlocked", unlocked)
	p:SetAttribute("StorageCapacity", cap)
	p:SetAttribute("StoredQuantity", stored)
	p:SetAttribute("IncomingStock", incoming or 0)
	p:SetAttribute("Discount", discount or 0)
	return p
end

-- 17a: General 50% fill target vs Fuel 100% full stock + IncomingStock dedup + Hidden/Locked/Garage filters
local envS = resetWorldAndRun()
envS.stationFolder:SetAttribute("Money", 1000)
envS.stationFolder:SetAttribute("EstBills", 50) -- 120% buffer = 60, reserve = 50 -> disposable = 890
local pWater = addShopProduct(envS.productsFolder, "Water", "General", true, 100, 10, 0, 0) -- target 50% -> +40 ($28)
local pBread = addShopProduct(envS.productsFolder, "Bread Bun", "General", true, 100, 10, 40, 0) -- effective 50 -> skipped
local pGas = addShopProduct(envS.productsFolder, "Gasoline87", "Fuel", true, 250, 20, 0, 0) -- fuel target 100% -> +230 ($138)
addShopProduct(envS.productsFolder, "Electricity", "Fuel", true, 250, 0, 0, 0) -- Hidden -> skipped
addShopProduct(envS.productsFolder, "Cake", "General", false, 100, 0, 0, 0) -- Unlocked=false -> skipped
addShopProduct(envS.productsFolder, "Mirror (Left)", "Garage", true, 24, 0, 0, 0) -- Garage OFF -> skipped

envS.uiState.controls.AutoBuyMaxCyclePctSlider:Set(100)
envS.uiState.controls.AutoBuyLowStockToggle:Set(true)
envS.stepTasks(2)

assertEq(#envS.shopFuncInvokes, 1, "TEST 17a sends 1 order")
assertEq(envS.shopFuncInvokes[1].action, "SendOrder", "Action is SendOrder")
local cart17a = envS.shopFuncInvokes[1].payload[1]
assertEq(cart17a["Water"], 40, "General fills to TargetFillLow 50% (40 bought, not 100%)")
assertEq(cart17a["Gasoline87"], 230, "Fuel fills to 100% full stock (230 bought)")
assertEq(cart17a["Bread Bun"], nil, "IncomingStock prevents double-ordering Bread Bun")
assertEq(cart17a["Electricity"], nil, "Hidden product Electricity skipped")
assertEq(cart17a["Cake"], nil, "Locked product Cake skipped")
assertEq(cart17a["Mirror (Left)"], nil, "Garage product skipped when CatGarage OFF")

-- 17b: Auto Buy Diskon (60% target) + Strict Discount Budget Cap (no rollover into Discount)
pWater:SetAttribute("StoredQuantity", 100)
pBread:SetAttribute("StoredQuantity", 100)
pBread:SetAttribute("IncomingStock", 0)
pGas:SetAttribute("StoredQuantity", 250)
local pBurger = addShopProduct(envS.productsFolder, "Hamburger", "General", true, 100, 26, 0, 0.25) -- 26>25 (no low trigger), price=2*0.75=1.50, target 60% wants +34 ($51)

envS.stationFolder:SetAttribute("Money", 200) -- bills(60)+reserve(50)=110 -> disposable=90
envS.uiState.controls.AutoBuyBudgetGeneralSlider:Set(50)
envS.uiState.controls.AutoBuyBudgetFuelSlider:Set(40)
envS.uiState.controls.AutoBuyBudgetDiscountSlider:Set(10) -- strictly 10% of $90 = $9.00
envS.uiState.controls.AutoBuyDiscountToggle:Set(true)
envS.advanceClock(5.0)
envS.uiState.controls["Cek & Beli Stock Sekarang"].Callback()

assertEq(#envS.shopFuncInvokes, 2, "TEST 17b sends discount order")
local cart17b = envS.shopFuncInvokes[2].payload[1]
assertEq(cart17b["Hamburger"], 6, "Strict Discount Cap limits Hamburger to $9.00 (6 units @ $1.50) even though Fuel/General spent $0")

-- 17c: Selective Rollover (unused Fuel budget flows into General Low Stock, staying <= CycleBudget)
pBurger:SetAttribute("StoredQuantity", 100)
pBurger:SetAttribute("Discount", 0)
pWater:SetAttribute("StoredQuantity", 0) -- wants 50 units = $35.00
envS.uiState.controls.AutoBuyDiscountToggle:Set(false)
envS.uiState.controls.AutoBuyBudgetGeneralSlider:Set(40) -- 40% of $60 = $24 (only 34 Water)
envS.uiState.controls.AutoBuyBudgetFuelSlider:Set(60) -- 60% of $60 = $36 unused -> should rollover to cover remaining 16 Water!
envS.stationFolder:SetAttribute("Money", 170) -- bills(60)+reserve(50)=110 -> disposable=60
envS.advanceClock(5.0)
envS.uiState.controls["Cek & Beli Stock Sekarang"].Callback()

assertEq(#envS.shopFuncInvokes, 3, "TEST 17c sends rollover order")
assertEq(envS.shopFuncInvokes[3].payload[1]["Water"], 50, "Selective rollover fills Water to Target 50% ($35 <= $60)")

-- 17d: All-day EstBills Buffer (120%) + Reserve Money protection at midday (12:00)
pWater:SetAttribute("StoredQuantity", 0)
envS.stationFolder:SetAttribute("Money", 120) -- 120 - (50*1.2=60) - 50 = $10 disposable
envS.uiState.controls.AutoBuyMaxCyclePctSlider:Set(60) -- 60% of $10 = $6.00 limit (max 8 Water @ $0.70 = $5.60)
envS.advanceClock(5.0)
envS.uiState.controls["Cek & Beli Stock Sekarang"].Callback()

assertEq(#envS.shopFuncInvokes, 4, "TEST 17d sends bills-protected order")
assertEq(envS.shopFuncInvokes[4].payload[1]["Water"], 8, "EstBills buffer 120% + Reserve caps cycle order at $6.00 (8 Water)")

-- 17e: ROI Tie-Breaker Priority when two products are equally empty (0/100) under tight budget
pWater:SetAttribute("StoredQuantity", 100)
pBread:SetAttribute("StoredQuantity", 0) -- Buy 0.45, Sell 1.20 -> ROI 167%
local pGum = addShopProduct(envS.productsFolder, "Bubble Gum", "General", true, 100, 0, 0, 0) -- Buy 0.65, Sell 1.35 -> ROI 108%
envS.stationFolder:SetAttribute("Money", 120) -- disposable = $10
envS.uiState.controls.AutoBuyMaxCyclePctSlider:Set(50) -- CycleBudget = $5.00
envS.advanceClock(5.0)
envS.uiState.controls["Cek & Beli Stock Sekarang"].Callback()

assertEq(#envS.shopFuncInvokes, 5, "TEST 17e sends ROI-prioritized order")
local cart17e = envS.shopFuncInvokes[5].payload[1]
assertEq(cart17e["Bread Bun"], 11, "Higher ROI Bread Bun prioritized first (11 units @ $0.45 = $4.95)")
assertEq(cart17e["Bubble Gum"], nil, "Lower ROI Bubble Gum waits for next cycle")

-- 17f: Anti-Markup Guard + Payment Fallback Auto->Wallet + TutorialMode Guard
pBread:SetAttribute("StoredQuantity", 100)
pGum:SetAttribute("StoredQuantity", 100)
local pPizza = addShopProduct(envS.productsFolder, "Pizza", "General", true, 100, 5, 0, -0.20) -- Markup with stock=5 -> skip!
envS.stationFolder:SetAttribute("Money", 500)
envS.advanceClock(5.0)
envS.uiState.controls["Cek & Beli Stock Sekarang"].Callback()
assertEq(#envS.shopFuncInvokes, 5, "Markup item with stock > 0 is NOT bought")

-- When stock == 0, emergency buy IS allowed; test Auto->Wallet fallback when Purchase permission false
pPizza:SetAttribute("StoredQuantity", 0)
envS.localPlayer:SetAttribute("Permission_PuchaseStock", false)
envS.uiState.controls.AutoBuyPaymentDropdown:Set({ "Auto (Station -> Wallet)" })
envS.advanceClock(5.0)
envS.uiState.controls["Cek & Beli Stock Sekarang"].Callback()
assertEq(#envS.shopFuncInvokes, 6, "Emergency 0-stock order fires via Wallet fallback")
assertEq(envS.shopFuncInvokes[6].payload[3], true, "useWallet flag is true on Wallet fallback")

-- TutorialMode blocks Auto Buy Stock
pPizza:SetAttribute("StoredQuantity", 100)
pWater:SetAttribute("StoredQuantity", 0)
Workspace:SetAttribute("TutorialMode", true)
envS.advanceClock(5.0)
envS.uiState.controls["Cek & Beli Stock Sekarang"].Callback()
assertEq(#envS.shopFuncInvokes, 6, "TutorialMode blocks Auto Buy Stock")
Workspace:SetAttribute("TutorialMode", false)

-- 17g: Shift Profit & Bills UI + Day Change Auto-Reset + Cleanup
local profitText1 = envS.uiState.controls["Proyeksi Profit & Bills (1 Shift)"].Content
assertTrue(string.find(profitText1, "Hari ke-1", 1, true) ~= nil, "Shift panel shows Day 1")
assertTrue(string.find(profitText1, "Order Shift: 6x", 1, true) ~= nil, "Shift panel tracks 6 orders")
assertTrue(string.find(profitText1, "Est. Bills: $50.00 (Buffer 120%: $60.00)", 1, true) ~= nil, "Shift panel shows Est. Bills & Buffer")
assertTrue(string.find(profitText1, "Est. Laba Kotor Stok:", 1, true) ~= nil, "Shift panel shows Gross Profit")

envS.uiState.controls.AutoBuyLowStockToggle:Set(false)
Workspace:SetAttribute("Day", 2)
envS.stepTasks(1)
local profitText2 = envS.uiState.controls["Proyeksi Profit & Bills (1 Shift)"].Content
assertTrue(string.find(profitText2, "Hari ke-2", 1, true) ~= nil, "Shift panel auto-resets on Day 2")
assertTrue(string.find(profitText2, "Order Shift: 0x ($0.00)", 1, true) ~= nil, "Shift order counters reset to 0 on Day 2")

envS.uiState.controls["Delete GUI (Full Cleanup)"].Callback()
envS.stepTasks(2)
assertEq(#envS.spawned, 0, "envS background loops exited cleanly")

os.clock = origClock
print("ALL_TESTS_PASSED")
