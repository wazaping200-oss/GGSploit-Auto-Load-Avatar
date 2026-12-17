-- Luau | Roblox client | Auto-Load Saved Avatar + Head Invisible + GGSploit Config
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local AssetService = game:GetService("AssetService")

local player = Players.LocalPlayer
local SAVE_FILE = "AvatarTool_saved.json"
local CONFIG_FOLDER = "GGSploitConfigs"
local GGSPLOIT_CONFIG_NAME = "default" -- Cambia aquí si guardaste con otro nombre

local EMOTES = {
	{ name = "Headless", id = 118305672904748 },
	{ name = "Korblox", id = 76878074357829 },
	{ name = "Invisible", id = 110348711077449 },
}

local BUNDLES = {
	{ name = "Levitation animation pack", id = 79 },
	{ name = "Zombie animation pack", id = 80 },
	{ name = "Ninja animation pack", id = 75 },
}

local emoteState = {}
local bundleCache = {}
local originals = {}
local activeBundle = nil

-- ===== FS HELPERS =====
local function fs_available()
	return type(readfile) == "function"
end

local function load_json_file(path)
	if not fs_available() then return nil, "readfile no disponible" end
	if type(isfile) == "function" and not isfile(path) then
		return nil, "no existe " .. path
	end
	local ok, raw = pcall(function() return readfile(path) end)
	if not ok or not raw then return nil, "readfile falló: " .. tostring(raw) end
	local ok2, data = pcall(function() return HttpService:JSONDecode(raw) end)
	if not ok2 or type(data) ~= "table" then return nil, "JSONDecode falló" end
	return data
end

local function get_character(wait_for_ready)
	local character = player.Character
	if wait_for_ready then
		local start = os.clock()
		while not character or not character.Parent do
			if os.clock() - start > 10 then return nil, nil, nil end
			task.wait(0.1)
			character = player.Character
		end
	end
	if not character then return nil, nil, nil end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if wait_for_ready and not humanoid then
		humanoid = character:WaitForChild("Humanoid", 10)
	end
	if not humanoid or humanoid.Health <= 0 then return nil, nil, nil end

	local animator = humanoid:FindFirstChildOfClass("Animator")
	if wait_for_ready and not animator then
		animator = humanoid:WaitForChild("Animator", 10)
	end
	if not animator then return nil, nil, nil end

	return character, humanoid, animator
end

-- ===== AVATAR HELPERS =====
local function table_to_humanoid_desc(data)
	local desc = Instance.new("HumanoidDescription")
	if type(data) ~= "table" then return desc end
	for prop, val in pairs(data.desc or {}) do
		pcall(function() desc[prop] = val end)
	end
	for prop, val in pairs(data.anims or {}) do
		pcall(function() desc[prop] = val end)
	end
	if type(data.accessories) == "table" then
		local accs = {}
		for i, a in ipairs(data.accessories) do
			local aType = Enum.AccessoryType.Hat
			for _, enumItem in ipairs(Enum.AccessoryType:GetEnumItems()) do
				if enumItem.Name == a.AccessoryType then aType = enumItem; break end
			end
			table.insert(accs, {
				AssetId = a.AssetId,
				AccessoryType = aType,
				IsLayered = a.IsLayered or false,
				Order = a.Order or i,
			})
		end
		pcall(function() desc:SetAccessories(accs, true) end)
	end
	return desc
end

local function find_character_attachment(character, name)
	for _, d in ipairs(character:GetDescendants()) do
		if d:IsA("Attachment") and d.Name == name and d.Parent:IsA("BasePart")
			and not d:FindFirstAncestorOfClass("Accessory")
			and not d:FindFirstAncestorOfClass("Hat")
			and not d:FindFirstAncestorOfClass("Tool")
		then return d end
	end
	return nil
end

local function fix_accessory(item, character)
	if not (item and item.Parent and character and character.Parent) then return end
	local handle = item:FindFirstChild("Handle")
	if not (handle and handle:IsA("BasePart")) then return end
	for _, d in ipairs(item:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = false; d.CanCollide = false; d.CanTouch = false; d.Massless = true
		end
	end
	for _, c in ipairs(handle:GetChildren()) do
		if c.Name == "AccessoryWeld" then c:Destroy() end
	end
	for _, att in ipairs(handle:GetChildren()) do
		if att:IsA("Attachment") then
			local target = find_character_attachment(character, att.Name)
			if target then
				local weld = Instance.new("Weld")
				weld.Name = "AccessoryWeld"; weld.Part0 = handle; weld.Part1 = target.Parent
				weld.C0 = att.CFrame; weld.C1 = target.CFrame; weld.Parent = handle
				return
			end
		end
	end
	local head = character:FindFirstChild("Head")
	if not head then return end
	local weld = Instance.new("Weld")
	weld.Name = "AccessoryWeld"; weld.Part0 = handle; weld.Part1 = head; weld.C0 = CFrame.new()
	weld.C1 = CFrame.new(0, head.Size.Y / 2, 0) * item.AttachmentPoint:Inverse()
	weld.Parent = handle
end

local function strip_equipped(character)
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Accessory") or child:IsA("Hat") or child:IsA("Shirt")
			or child:IsA("Pants") or child:IsA("ShirtGraphic") or child:IsA("BodyColors")
			or child:IsA("CharacterMesh")
		then
			child:Destroy()
		end
	end
end

local function make_head_invisible()
	local character = player.Character
	if not character then return end
	local head = character:FindFirstChild("Head")
	if not head then return end

	pcall(function()
		head.Transparency = 1
		head.LocalTransparencyModifier = 1
		head.CanCollide = false
		head.CanTouch = false
		head.CanQuery = false
		head.Massless = true

		for _, d in ipairs(head:GetDescendants()) do
			if d:IsA("Decal") or d:IsA("SpecialMesh") or d:IsA("MeshPart") then
				if not d:FindFirstAncestorOfClass("Accessory")
					and not d:FindFirstAncestorOfClass("Hat")
				then
					pcall(function()
						d.Transparency = 1
						if d:IsA("BasePart") then
							d.CanCollide = false
							d.CanTouch = false
							d.CanQuery = false
						end
					end)
				end
			end
		end
	end)
end

local function align_hair_to_head()
	local character = player.Character
	if not character then return end
	local head = character:FindFirstChild("Head")
	if not head then return end

	for _, acc in ipairs(character:GetChildren()) do
		if acc:IsA("Accessory") or acc:IsA("Hat") then
			local handle = acc:FindFirstChild("Handle")
			if handle and handle:IsA("BasePart") then
				local weld = handle:FindFirstChild("AccessoryWeld")
				if weld and weld:IsA("Weld") and weld.Part1 == head then
					local offset = CFrame.new()
					if acc:IsA("Accoutrement") and acc.AttachmentPoint then
						offset = acc.AttachmentPoint:Inverse()
					end
					local targetCFrame = head.CFrame * offset
					local rel = head.CFrame:Inverse() * targetCFrame
					weld.C0 = rel
					weld.C1 = CFrame.new()
					handle.CFrame = targetCFrame
				end
			end
		end
	end
end

local function restore_avatar_from_serialized(data)
	if type(data) ~= "table" then return false, "datos inválidos" end
	local character, humanoid = get_character(true)
	if not character or not humanoid then return false, "no character/humanoid yet" end

	make_head_invisible()
	strip_equipped(character)

	if type(data.desc) == "table" then
		local hd = table_to_humanoid_desc(data.desc)
		pcall(function() humanoid:ApplyDescription(hd) end)
	end

	if type(data.body) == "table" then
		local bc = Instance.new("BodyColors")
		bc.HeadColor = BrickColor.new(data.body.head or "Medium stone grey")
		bc.TorsoColor = BrickColor.new(data.body.torso or "Medium stone grey")
		bc.LeftArmColor = BrickColor.new(data.body.leftArm or "Medium stone grey")
		bc.RightArmColor = BrickColor.new(data.body.rightArm or "Medium stone grey")
		bc.LeftLegColor = BrickColor.new(data.body.leftLeg or "Medium stone grey")
		bc.RightLegColor = BrickColor.new(data.body.rightLeg or "Medium stone grey")
		bc.Parent = character
	end

	if data.shirt and data.shirt ~= "" then
		local s = Instance.new("Shirt"); s.ShirtTemplate = data.shirt; s.Parent = character
	end
	if data.pants and data.pants ~= "" then
		local p = Instance.new("Pants"); p.PantsTemplate = data.pants; p.Parent = character
	end
	if data.graphic and data.graphic ~= "" then
		local g = Instance.new("ShirtGraphic"); g.Graphic = data.graphic; g.Parent = character
	end

	for _, m in ipairs(data.meshes or {}) do
		local cm = Instance.new("CharacterMesh")
		if m.bodyPart ~= "" and Enum.BodyPart[m.bodyPart] then cm.BodyPart = Enum.BodyPart[m.bodyPart] end
		cm.MeshId = m.meshId or ""
		cm.BaseTextureId = m.baseTextureId or ""
		cm.OverlayTextureId = m.overlayTextureId or ""
		cm.Parent = character
	end

	if (data.rightLeg and data.rightLeg > 0) or (data.leftLeg and data.leftLeg > 0) or (data.head and data.head > 0) then
		local desc = humanoid:GetAppliedDescription()
		if desc then
			if data.rightLeg and data.rightLeg > 0 then desc.RightLeg = data.rightLeg end
			if data.leftLeg and data.leftLeg > 0 then desc.LeftLeg = data.leftLeg end
			if data.head and data.head > 0 then desc.Head = data.head end
			pcall(function() humanoid:ApplyDescription(desc) end)
		end
	end

	for _, a in ipairs(data.accessories or {}) do
		local acc = Instance.new(a.class == "Hat" and "Hat" or "Accessory")
		acc.Name = a.name or "Accessory"
		local handle = Instance.new("Part")
		handle.Name = "Handle"; handle.Size = Vector3.new(1, 1, 1); handle.Parent = acc
		if a.meshId and a.meshId ~= "" then
			local sm = Instance.new("SpecialMesh"); sm.MeshId = a.meshId; sm.TextureId = a.textureId or ""; sm.Parent = handle
		end
		if a.textureId and a.textureId ~= "" then
			local dec = Instance.new("Decal"); dec.Texture = a.textureId; dec.Parent = handle
		end
		pcall(function() humanoid:AddAccessory(acc) end)
		fix_accessory(acc, character)
		task.delay(0.3, fix_accessory, acc, character)
	end

	task.wait(0.3)
	make_head_invisible()
	task.wait(0.1)
	align_hair_to_head()

	return true, "Avatar guardado aplicado"
end

-- ===== GGSploit BUNDLE/EMOTE HELPERS =====
local function loadObjects(assetId)
	local ok, objects = pcall(function()
		return game:GetObjects("rbxassetid://" .. assetId)
	end)
	if ok and objects and objects[1] then return objects end
	return nil
end

local function collectAnimations(root)
	local found = root:GetDescendants()
	table.insert(found, root)
	local animations = {}
	for _, obj in ipairs(found) do
		if obj:IsA("Animation") then table.insert(animations, obj) end
	end
	return animations
end

local function stopEmote(index)
	local state = emoteState[index]
	if state then
		state.token = (state.token or 0) + 1
		if state.track then
			pcall(function() state.track:Stop(0.2); state.track:Destroy() end)
		end
	end
	emoteState[index] = nil
end

local function startEmote(index, silent)
	local emote = EMOTES[index]
	if not emote then return end
	stopEmote(index)

	local state = { token = 1, track = nil }
	emoteState[index] = state

	local animationId = nil
	local objects = loadObjects(emote.id)
	if objects then
		for _, root in ipairs(objects) do
			local animation = collectAnimations(root)[1]
			if animation and not animationId then animationId = animation.AnimationId end
			root:Destroy()
		end
	end
	if emoteState[index] ~= state or not animationId then return end

	local character, humanoid, animator = get_character(true)
	if not character or emoteState[index] ~= state then return end

	local animation = Instance.new("Animation")
	animation.AnimationId = animationId
	local ok, track = pcall(function() return animator:LoadAnimation(animation) end)
	animation:Destroy()
	if not ok or emoteState[index] ~= state then
		pcall(function() if track then track:Destroy() end end)
		return
	end

	state.track = track
	track.Priority = Enum.AnimationPriority.Action4
	track.Looped = true

	local start = os.clock()
	while track.Length == 0 and os.clock() - start < 5 do
		task.wait(0.1)
		if emoteState[index] ~= state then return end
	end
	if track.Length == 0 then return end

	track:Play(0.2, 1)
end

local function fetchBundle(bundleId)
	if bundleCache[bundleId] then return bundleCache[bundleId] end
	local ok, details = pcall(function() return AssetService:GetBundleDetailsAsync(bundleId) end)
	if not ok then return nil end

	local list = {}
	for _, item in ipairs(details.Items) do
		if item.Type == "Asset" then
			local objects = loadObjects(item.Id)
			if objects then
				for _, root in ipairs(objects) do
					for _, animation in ipairs(collectAnimations(root)) do
						if animation.Parent then
							table.insert(list, {
								slot = animation.Parent.Name:lower(),
								name = animation.Name,
								id = animation.AnimationId,
							})
						end
					end
					root:Destroy()
				end
			end
		end
	end

	if #list == 0 then return nil end
	bundleCache[bundleId] = list
	return list
end

local function refreshAnimate(character, humanoid, animator)
	local animate = character:FindFirstChild("Animate")
	if not animate then return end
	animate.Disabled = true

	local ours = {}
	for _, state in pairs(emoteState) do
		if state.track then ours[state.track] = true end
	end
	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		if not ours[track] then track:Stop(0) end
	end

	task.wait()
	animate.Disabled = false
	humanoid:ChangeState(Enum.HumanoidStateType.Landed)
end

local function restoreOriginals()
	for animation, id in pairs(originals) do
		if animation.Parent then animation.AnimationId = id end
	end
	table.clear(originals)
end

local function applyBundleToCharacter(index, list, character, humanoid, animator)
	table.clear(originals)
	local changed = 0
	local animate = character:FindFirstChild("Animate")
	if not animate then return 0, "Este juego no usa Animate" end

	for _, entry in ipairs(list) do
		local folder = animate:FindFirstChild(entry.slot)
		local target = folder and (folder:FindFirstChild(entry.name) or folder:FindFirstChildOfClass("Animation"))
		if target and target:IsA("Animation") then
			if originals[target] == nil then originals[target] = target.AnimationId end
			target.AnimationId = entry.id
			changed = changed + 1
		end
	end

	if changed > 0 then
		refreshAnimate(character, humanoid, animator)
		return changed, nil
	end
	return 0, "Animate no es compatible"
end

local function applyGGSploitConfig(data)
	if type(data) ~= "table" then return false, "config inválida" end

	local character, humanoid, animator = get_character(true)
	if not character then return false, "no character" end

	for index in ipairs(EMOTES) do stopEmote(index) end
	restoreOriginals()
	activeBundle = nil

	local targetBundleIndex = type(data.bundle) == "number" and BUNDLES[data.bundle] and data.bundle or nil
	if targetBundleIndex then
		local list = fetchBundle(BUNDLES[targetBundleIndex].id)
		if list then
			local changed = applyBundleToCharacter(targetBundleIndex, list, character, humanoid, animator)
			if changed > 0 then activeBundle = targetBundleIndex end
		end
	end

	if type(data.emotes) == "table" then
		for _, emoteIndex in ipairs(data.emotes) do
			if type(emoteIndex) == "number" and EMOTES[emoteIndex] then
				task.spawn(function() startEmote(emoteIndex, true) end)
			end
		end
	end

	return true, "Config GGSploit cargada"
end

-- ===== MAIN AUTO-LOAD =====
local function load_all()
	local avatarData, avatarErr = load_json_file(SAVE_FILE)
	if not avatarData then
		warn("[AutoLoad] Avatar: " .. tostring(avatarErr))
	end

	local configPath = CONFIG_FOLDER .. "/" .. GGSPLOIT_CONFIG_NAME .. ".json"
	local configData, configErr = load_json_file(configPath)
	if not configData then
		warn("[AutoLoad] GGSploit config: " .. tostring(configErr))
	end

	local function try_apply()
		local character, humanoid = get_character(false)
		if not character or not humanoid then return false end
		if humanoid.Health <= 0 then return false end

		if avatarData then
			local ok, msg = restore_avatar_from_serialized(avatarData)
			warn("[AutoLoad] Avatar: " .. tostring(msg))
		end
		if configData then
			local ok, msg = applyGGSploitConfig(configData)
			warn("[AutoLoad] GGSploit: " .. tostring(msg))
		end
		return true
	end

	task.spawn(function()
		for _ = 1, 20 do
			if try_apply() then return end
			task.wait(0.5)
		end
	end)

	player.CharacterAdded:Connect(function()
		task.wait(0.5)
		try_apply()
	end)
end

load_all()
