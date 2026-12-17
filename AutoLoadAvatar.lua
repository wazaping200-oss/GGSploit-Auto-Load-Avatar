-- Luau | Roblox client | Auto-Load Saved Avatar + Head Invisible + Hair at Head Position
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local player = Players.LocalPlayer
local SAVE_FILE = "AvatarTool_saved.json"

local function fs_available()
	return type(readfile) == "function"
end

local function load_snapshot_from_file()
	if not fs_available() then return nil, "readfile no disponible" end
	if type(isfile) == "function" and not isfile(SAVE_FILE) then
		return nil, "no existe " .. SAVE_FILE
	end
	local ok, raw = pcall(function() return readfile(SAVE_FILE) end)
	if not ok or not raw then return nil, "readfile falló: " .. tostring(raw) end
	local ok2, data = pcall(function() return HttpService:JSONDecode(raw) end)
	if not ok2 or type(data) ~= "table" then return nil, "JSONDecode falló" end
	return data
end

local function get_character()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return character, humanoid
end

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

-- Hace la Head invisible e intangible SIN destruirla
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

-- Coloca el pelo/accesorios de cabeza exactamente en la posición de la Head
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
					-- Hacemos que el Handle coincida con el CFrame de la Head
					-- (respetando el AttachmentPoint si existe para no romper el offset del pelo)
					local offset = CFrame.new()
					if acc:IsA("Accoutrement") and acc.AttachmentPoint then
						-- AttachmentPoint se aplica desde la Head
						offset = acc.AttachmentPoint:Inverse()
					end
					-- Posición: centro de la Head
					local targetCFrame = head.CFrame * offset
					-- Recalculamos el weld para que Handle quede exactamente ahí
					local rel = head.CFrame:Inverse() * targetCFrame
					weld.C0 = rel
					weld.C1 = CFrame.new()
					handle.CFrame = targetCFrame
				else
					-- Si no es un accesorio soldado a Head, lo ignoramos
				end
			end
		end
	end
end

local function restore_from_serialized(data)
	if type(data) ~= "table" then return false, "datos inválidos" end
	local character, humanoid = get_character()
	if not character or not humanoid then return false, "no character/humanoid yet" end

	-- 1) Ocultar e intangibilizar la Head (sin destruirla)
	make_head_invisible()

	-- 2) Limpiar lo equipado actual
	strip_equipped(character)

	-- 3) Aplicar HumanoidDescription guardada
	if type(data.desc) == "table" then
		local hd = table_to_humanoid_desc(data.desc)
		pcall(function() humanoid:ApplyDescription(hd) end)
	end

	-- 4) BodyColors, ropa, meshes...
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

	-- 5) Añadir accesorios (pelo, sombreros...)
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

	-- 6) Re-ocultar la cabeza y alinear el pelo a la posición de la Head
	task.wait(0.3)
	make_head_invisible()
	task.wait(0.1)
	align_hair_to_head()

	return true, "Avatar guardado aplicado, cabeza invisible y pelo alineado con la Head"
end

local function auto_load_saved_avatar()
	if not fs_available() then
		warn("[AutoLoad] readfile no disponible")
		return
	end
	local data, err = load_snapshot_from_file()
	if not data then
		warn("[AutoLoad] No se pudo cargar: " .. tostring(err))
		return
	end

	local function try_apply()
		local character, humanoid = get_character()
		if not character or not humanoid then return false end
		if humanoid.Health <= 0 then return false end
		local ok, msg = restore_from_serialized(data)
		if ok then
			warn("[AutoLoad] " .. tostring(msg))
		else
			warn("[AutoLoad] Falló: " .. tostring(msg))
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

auto_load_saved_avatar()
