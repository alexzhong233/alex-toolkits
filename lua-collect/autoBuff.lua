local reSupply = require("autoBuff.itemSetAutoResupply");
local autoDango = require("autoBuff.AutoDango");

local AtkItems = {
	[68157918] = {0}, -- Mega Demondrug (大鬼人药)
	[68157917] = {0}, -- Demondrug (鬼人药)
	[68157919] = {0, 0}, -- Might Seed (鬼人种子)
	[68157920] = {0, 0}, -- Demon Powder (鬼人粉尘)
}
	
local DefItems = {
	[68157923] = {0}, -- Mega Armorskin (大硬化药)
	[68157922] = {0}, -- Armorskin (硬化药)
	[68157924] = {0, 0}, -- Adamant Seed (硬化种子)
	[68157925] = {0, 0}, -- Hardshell Powder (硬化粉尘)
}
	
local EtcItems = {
	[68157913] = {0}, -- Dash Juice (强走药)
	[68157909] = {0}, -- Gourmet Fish (刺身鱼)
	[68157911] = {0}, -- Immunizer (活力剂)
}

local rollBack = {
	[68157918] = {0},
	[68157917] = {0},
	[68157919] = {0},
	[68157920] = {0},
	[68157923] = {0},
	[68157922] = {0},
	[68157924] = {0},
	[68157925] = {0},
	[68157913] = {0},
	[68157909] = {0},
	[68157911] = {0},
}

local mySetList = {};
local dangoList = {};

-- function is_module_available(name)
-- 	if package.loaded[name] then
-- 		return true;
-- 	else
-- 		for _, searcher in ipairs(package.searchers or package.loaders) do
-- 			local loader = searcher(name);

-- 			if type(loader) == 'function' then
-- 				package.preload[name] = loader;
-- 				return true;
-- 			end
-- 		end

-- 		return false;
-- 	end
-- end

local function stringSplit(str, sp)
  local result = {}
  local i = 0
  local j = 0
  local num = 1
  local pos = 0
  while true do
    i, j = string.find(str, sp, i + 1)
    if i == nil then
      if num ~= 1 then
        result[num] = string.sub(str, pos, string.len(str))
      end
      break
    end
    result[num] = string.sub(str, pos, i - 1)
    pos = i + string.len(sp)
    num = num + 1
  end
  return result
end

function FindIndex(table, value, nullable)
	for i = 1, #table do
		if table[i] == value then
			return i;
		end
	end

	if not nullable then
		return 1;
	end
	
    return nil;
end

function FindValue(table, value)
	for k,v in pairs(table) do
		if k == value then
			return table[k];
		end
	end
	
    return nil;
end

local lastResupplyTime = 0
local resupplyDelay = 10  -- 5秒延迟
local check = true;
local timeCk = false;
local questStart = false;
local endQuest = false;
local resetQuest = false;
local resetQuestCk = false;
local death = false;
local startTime = 0;
local settingsPath = "autoBuff.json";
local findDango = true;
local findSupply = true;

if reSupply == nil then
	findSupply = false;
end

if autoDango == nil then
	autoDango = false;
end

-- if is_module_available("AutoDango") then
-- 	findDango = true;
-- end

-- if is_module_available("itemSetAutoResupply") then
-- 	findSupply = true;
-- end

local settings = json.load_file(settingsPath) or {};
settings.showMessage = settings.showMessage == nil and true or settings.showMessage;
settings.Dango = settings.Dango == nil and findDango or settings.Dango;
settings.Supply = settings.Supply == nil and findSupply or settings.Supply;
settings.maoSupply = settings.maoSupply == nil and findSupply  or settings.maoSupply;
settings.maoDango = settings.maoDango == nil and  findDango or settings.maoDango;
settings.maoBuff = settings.maoBuff == nil and  true or settings.maoBuff;
settings.start = settings.start == nil and true or settings.start;
settings.pose = settings.pose == nil and true or settings.pose;
settings.auto = settings.auto == nil and true or settings.auto;
settings.mySetListIndex = settings.mySetListIndex == nil and 1 or settings.mySetListIndex;
settings.dangoListIndex = settings.dangoListIndex == nil and 1 or settings.dangoListIndex;
settings.Items = settings.Items

local function fixOldConfig()
	local doWrite = false

	if settings.maoBuff == nil then
		settings.maoBuff = true
		doWrite = true
	end

	if settings.Dango == nil then
		settings.Dango = true
		doWrite = true
	end

	if settings.maoDango == nil then
		settings.maoDango = true
		doWrite = true
	end

	if not findDango then
		settings.Dango = false
		settings.maoDango = false
		settings.noDango = true
		doWrite = true
	end

	if findDango then
		settings.noDango = false
		doWrite = true
	end

	if settings.Supply == nil then
		settings.Supply = true
		doWrite = true
	end

	if settings.maoSupply == nil then
		settings.maoSupply = true
		doWrite = true
	end

	if not findSupply then
		settings.Supply = false
		settings.maoSupply = false
		settings.noSupply = true
		doWrite = true
	end
	
	if findSupply then
		settings.noSupply = false
		doWrite = true
	end

	if settings.start == nil then
		settings.start = true
		doWrite = true
	end
	
	if settings.pose == nil then
		settings.pose = true
		doWrite = true
	end

	if settings.miao == nil then
		settings.miao = true
		doWrite = true
	end

	if settings.auto == nil then
		settings.auto = true
		doWrite = true
	end
	
	if settings.mySetListIndex == nil then
		settings.mySetListIndex = 1
		doWrite = true
	end
	
	if settings.dangoListIndex == nil then
		settings.dangoListIndex = 1
		doWrite = true
	end
	
	if settings.Items == nil then
		settings.Items = {
			MegaDemondrug = true,
			Demondrug = true,
			MightSeed = true,
			DemonPowder = true,
			MegaArmorskin = true,
			Armorskin = true,
			AdamantSeed = true,
			HardshellPowder = true,
			DashJuice = true,
			GourmetFish = true,
			Immunizer = true,
		}
		doWrite = true
	end

	if doWrite then
		json.dump_file(settingsPath, settings)
	end
end

if json ~= nil then
    local file = json.load_file(settingsPath)
    if file ~= nil then
		settings = file
		fixOldConfig()
    else
        json.dump_file(settingsPath, settings)
    end
end

local function GetTime()
	local get_UpTimeSecond = sdk.find_type_definition("via.Application"):get_method("get_UpTimeSecond")
	
	return get_UpTimeSecond:call(nil)
end

local function createMessage(message)
    local result = nil
    
    if #message == 0 then
        return result;
    end
    
    result = "<COL RED>自动buff激活！</COL>"
    
    for k, v in pairs(message) do
        -- 攻击类
        if v == 68157918 then
            result = result .. "\n 大鬼人药 - <COL>吃!</COL>"
        end
        
        if v == 68157917 then
            result = result .. "\n 鬼人药 - <COL>吃!</COL>"
        end
        
        if v == 68157919 then
            result = result .. "\n 鬼人种子 - <COL>吃!</COL>"
        end
        
        if v == 68157920 then
            result = result .. "\n 鬼人粉尘 - <COL>吃!</COL>"
        end
        
        -- 防御类
        if v == 68157923 then
            result = result .. "\n 大硬化药 - <COL>吃!</COL>"
        end
        
        if v == 68157922 then
            result = result .. "\n 硬化药 - <COL>吃!</COL>"
        end
        
        if v == 68157924 then
            result = result .. "\n 硬化种子 - <COL>吃!</COL>"
        end
        
        if v == 68157925 then
            result = result .. "\n 硬化粉尘 - <COL>吃!</COL>"
        end
        
        -- 其他
        if v == 68157913 then
            result = result .. "\n 强走药 - <COL>吃!</COL>"
        end
        
        if v == 68157909 then
            result = result .. "\n 刺身鱼 - <COL>吃!</COL>"
        end
        
        if v == 68157911 then
            result = result .. "\n 活力剂 - <COL>吃!</COL>"
        end
    end
    
    return result;
end


local function getStaminaBuffCage()
	local stamina = 0;
	local EquipDataManager = sdk.get_managed_singleton("snow.data.EquipDataManager");
	local ContentsIdDataManager = sdk.get_managed_singleton("snow.data.ContentsIdDataManager");
	local EquipList = EquipDataManager:get_field("<EquipDataList>k__BackingField"):get_elements();
	local buffCage = ContentsIdDataManager:get_field("_NormalData");
	local buffCageList = buffCage:get_field("_BaseUserData"):get_field("_Param"):get_elements()
	local getLvBuffCageData = EquipList[8]:call("getLvBuffCageData");
	local id = getLvBuffCageData:call("get_Id");
	local name = getLvBuffCageData:call("get_Name");
	
	for k, v in pairs(buffCageList) do
		local data = buffCageList[k]
		local dataId = data:get_field("_Id")
		local buffLimit = data:get_field("_StatusBuffLimit"):get_elements()
		
		if id == dataId then
			stamina = buffLimit[2]:get_field("mValue")
		end
	end
	
	return (stamina + 150) * 30;
end

local function buff_start()
	local DataManager = sdk.get_managed_singleton("snow.data.DataManager");
	local inventory = DataManager:get_field("_ItemPouch"):get_field("<VirtualSortInventoryList>k__BackingField"):get_elements();
	local NomalInventoryListData = inventory[1]:get_field("mItems"):get_elements();
	local playerDataManager = sdk.get_managed_singleton("snow.player.PlayerManager");
	local PlayerIndex = playerDataManager:call("findMasterPlayer"):call("getPlayerIndex");
	local playerList = playerDataManager:get_field("<PlayerData>k__BackingField"):get_elements();
	local player = sdk.get_managed_singleton("snow.player.PlayerManager"):call("findMasterPlayer");
	local message = {};
	
	for k, v in pairs(AtkItems) do
		for index = 1, #NomalInventoryListData do
			local playerItemPounchData = NomalInventoryListData[index];
			local id = playerItemPounchData:get_field("_ItemCount"):get_field("_Id");
			local num = playerItemPounchData:get_field("_ItemCount"):get_field("_Num");
			
			if id == k then
				if num ~= 0 then
					if (k == 68157918 and settings.Items.MegaDemondrug) or (k == 68157917 and settings.Items.Demondrug) then
						if playerList[PlayerIndex + 1]:get_field("_AtkUpAlive") == 0 then
							playerList[PlayerIndex + 1]:set_field("_AtkUpAlive", v[1]);
							player:call("setEffect", 100, 110);
							if not Infinite then
								sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, k, 1);
								rollBack[k][1] = (rollBack[k][1] + 1);
							end
							table.insert(message, k);
						end
					elseif k == 68157919 and settings.Items.MightSeed then
						playerList[PlayerIndex + 1]:set_field("_AtkUpBuffSecond", v[1]);
						playerList[PlayerIndex + 1]:set_field("_AtkUpBuffSecondTimer", (v[2] * 60));
						player:call("setEffect", 100, 110);
						if not Infinite then
							sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, k, 1);
							rollBack[k][1] = (rollBack[k][1] + 1);
						end
						table.insert(message, k);
					elseif k == 68157920 and settings.Items.DemonPowder then
						playerList[PlayerIndex + 1]:set_field("_AtkUpItemSecond", v[1]);
						playerList[PlayerIndex + 1]:set_field("_AtkUpItemSecondTimer", (v[2]* 60));
						player:call("setEffect", 100, 110);
						if not Infinite then
							sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, k, 1);
							rollBack[k][1] = (rollBack[k][1] + 1);
						end
						table.insert(message, k);
					end
				end
			end
		end
	end
	
	for k, v in pairs(DefItems) do
		for index = 1, #NomalInventoryListData do
			local playerItemPounchData = NomalInventoryListData[index];
			local id = playerItemPounchData:get_field("_ItemCount"):get_field("_Id");
			local num = playerItemPounchData:get_field("_ItemCount"):get_field("_Num");
			
			if id == k then
				if num ~= 0 then
					if (k == 68157923 and settings.Items.MegaArmorskin) or (k == 68157922 and settings.Items.Armorskin) then
						if playerList[PlayerIndex + 1]:get_field("_DefUpAlive") == 0 then
							playerList[PlayerIndex + 1]:set_field("_DefUpAlive", v[1]);
							player:call("setEffect", 100, 111);
							if not Infinite then
								sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, k, 1);
								rollBack[k][1] = (rollBack[k][1] + 1);
							end
							table.insert(message, k);
						end
					elseif k == 68157924 and settings.Items.AdamantSeed then
						playerList[PlayerIndex + 1]:set_field("_DefUpBuffSecond", v[1]);
						playerList[PlayerIndex + 1]:set_field("_DefUpBuffSecondTimer", (v[2]* 60));
						player:call("setEffect", 100, 111);
						if not Infinite then
							sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, k, 1);
							rollBack[k][1] = (rollBack[k][1] + 1);
						end
						table.insert(message, k);
					elseif k == 68157925 and settings.Items.HardshellPowder then
						playerList[PlayerIndex + 1]:set_field("_DefUpItemSecond", v[1]);
						playerList[PlayerIndex + 1]:set_field("_DefUpItemSecondTimer", (v[2]* 60));
						player:call("setEffect", 100, 111);
						if not Infinite then
							sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, k, 1);
							rollBack[k][1] = (rollBack[k][1] + 1);
						end
						table.insert(message, k);
					end
				end
			end
		end
	end
	
	for k, v in pairs(EtcItems) do
		for index = 1, #NomalInventoryListData do
			local playerItemPounchData = NomalInventoryListData[index];
			local id = playerItemPounchData:get_field("_ItemCount"):get_field("_Id");
			local num = playerItemPounchData:get_field("_ItemCount"):get_field("_Num");
			
			if id == k then
				if num ~= 0 then
					if k == 68157913 and settings.Items.DashJuice then
						local stamina = playerList[PlayerIndex + 1]:get_field("_stamina");
						local staminaMax = playerList[PlayerIndex + 1]:get_field("_staminaMax");
						local StaminaBuffCage = getStaminaBuffCage();
						
						if StaminaBuffCage < (stamina + 1500) then
							stamina = StaminaBuffCage;
						else
							stamina = (stamina + 1500);
						end
						
						if StaminaBuffCage < (staminaMax + 1500) then
							staminaMax = StaminaBuffCage;
						else
							staminaMax = (staminaMax + 1500);
						end

						playerList[PlayerIndex + 1]:set_field("_StaminaUpBuffSecondTimer", (v[1]* 60));
						playerList[PlayerIndex + 1]:set_field("_stamina", stamina);
						playerList[PlayerIndex + 1]:set_field("_staminaMax", staminaMax);
						player:call("setEffect", 100, 102);
						if not Infinite then
							sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, k, 1);
							rollBack[k][1] = (rollBack[k][1] + 1);
						end
						table.insert(message, k);
					elseif k == 68157909 and settings.Items.GourmetFish then
						playerList[PlayerIndex + 1]:set_field("_FishRegeneEnableTimer", (v[1]* 60));
						player:call("setEffect", 100, 100);
						if not Infinite then
							sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, k, 1);
							rollBack[k][1] = (rollBack[k][1] + 1);
						end
						table.insert(message, k);
					elseif k == 68157911 and settings.Items.Immunizer then
						playerList[PlayerIndex + 1]:set_field("_VitalizerTimer", (v[1]* 60));
						player:call("setEffect", 100, 102);
						if not Infinite then
							sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, k, 1);
							rollBack[k][1] = (rollBack[k][1] + 1);
						end
						table.insert(message, k);
					end
				end
			end
		end
	end
	message = createMessage(message)
	if message then
		if settings.showMessage then
			local chatManager = sdk.get_managed_singleton("snow.gui.ChatManager");
			chatManager:call("reqAddChatInfomation", message, 2289944406);
		end
	end
end

local function buff_init()
	local playerDataManager = sdk.get_managed_singleton("snow.player.PlayerManager");
	local dataList = playerDataManager:get_field("_PlayerUserDataItemParameter");
	
	for k, v in pairs(AtkItems) do
		if k == 68157919 then
			v[1] = dataList:get_field("_MightSeedAtkUp");
			v[2] = dataList:get_field("_MightSeedTimer");
		elseif k == 68157917 then
			v[1] = dataList:get_field("_DemondrugAtkUp");
		elseif k == 68157918 then
			v[1] = dataList:get_field("_GreatDemondrugAtkUp");
		elseif k == 68157920 then
			v[1] = dataList:get_field("_DemondrugPowderAtkUp");
			v[2] = dataList:get_field("_DemondrugPowderTimer");
		end
	end
	
	for k, v in pairs(DefItems) do
		if k == 68157924 then
			v[1] = dataList:get_field("_AdamantSeedDefUp");
			v[2] = dataList:get_field("_AdamantSeedTimer");
		elseif k == 68157922 then
			v[1] = dataList:get_field("_ArmorSkinDefUp");
		elseif k == 68157923 then
			v[1] = dataList:get_field("_GreatArmorSkinDefUp");
		elseif k == 68157925 then
			v[1] = dataList:get_field("_ArmorSkinPowderDefUp");
			v[2] = dataList:get_field("_ArmorSkinPowderTimer");
		end
	end
	
	for k, v in pairs(EtcItems) do
		if k == 68157913 then
			v[1] = dataList:get_field("_StaminaUpBuffSecond");
		elseif k == 68157909 then
			v[1] = dataList:get_field("_WellDoneFishEnableTimer");
		elseif k == 68157911 then
			v[1] = dataList:get_field("_VitalizerTimer");
		end
	end
end

local function buffTimeCk()
	local DataManager = sdk.get_managed_singleton("snow.data.DataManager");
	local inventory = DataManager:get_field("_ItemPouch"):get_field("<VirtualSortInventoryList>k__BackingField"):get_elements();
	local NomalInventoryListData = inventory[1]:get_field("mItems"):get_elements();
	local playerDataManager = sdk.get_managed_singleton("snow.player.PlayerManager");
	local PlayerIndex = playerDataManager:call("findMasterPlayer"):call("getPlayerIndex");
	local playerList = playerDataManager:get_field("<PlayerData>k__BackingField"):get_elements();
	local player = sdk.get_managed_singleton("snow.player.PlayerManager"):call("findMasterPlayer");
	local message = {};
	
	if playerList[PlayerIndex + 1]:get_field("_AtkUpAlive") == 0 then
		for k, v in pairs(NomalInventoryListData) do
			local id = v:get_field("_ItemCount"):get_field("_Id");
			local num = v:get_field("_ItemCount"):get_field("_Num");
			
			if id == 68157918 and settings.Items.MegaDemondrug then
				if 0 < num then
					playerList[PlayerIndex + 1]:set_field("_AtkUpAlive", AtkItems[id][1]);
					player:call("setEffect", 100, 110);
					if not Infinite then
						sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
						rollBack[id][1] = (rollBack[id][1] + 1);
					end
					table.insert(message, id);
				end
			end
		end
		
		if playerList[PlayerIndex + 1]:get_field("_AtkUpAlive") == 0 then
			for k, v in pairs(NomalInventoryListData) do
				local id = v:get_field("_ItemCount"):get_field("_Id");
				local num = v:get_field("_ItemCount"):get_field("_Num");
				
				if id == 68157917 and settings.Items.Demondrug then
					if 0 < num then
						playerList[PlayerIndex + 1]:set_field("_AtkUpAlive", AtkItems[id][1]);
						player:call("setEffect", 100, 110);
						if not Infinite then
							sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
							rollBack[id][1] = (rollBack[id][1] + 1);
						end
						table.insert(message, id);
					end
				end
			end
		end
	end
	
	if playerList[PlayerIndex + 1]:get_field("_AtkUpBuffSecondTimer") == 0 then
		for k, v in pairs(NomalInventoryListData) do
			local id = v:get_field("_ItemCount"):get_field("_Id");
			local num = v:get_field("_ItemCount"):get_field("_Num");
			
			if id == 68157919 and settings.Items.MightSeed then
				if 0 < num then
					playerList[PlayerIndex + 1]:set_field("_AtkUpBuffSecond", AtkItems[id][1]);
					playerList[PlayerIndex + 1]:set_field("_AtkUpBuffSecondTimer", (AtkItems[id][2] * 60));
					player:call("setEffect", 100, 110);
					if not Infinite then
						sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
						rollBack[id][1] = (rollBack[id][1] + 1);
					end
					table.insert(message, id);
				end
			end
		end
	end
	
	if playerList[PlayerIndex + 1]:get_field("_AtkUpItemSecondTimer") == 0 then
		for k, v in pairs(NomalInventoryListData) do
			local id = v:get_field("_ItemCount"):get_field("_Id");
			local num = v:get_field("_ItemCount"):get_field("_Num");
			
			if id == 68157920 and settings.Items.DemonPowder then
				if 0 < num then
					playerList[PlayerIndex + 1]:set_field("_AtkUpItemSecond", AtkItems[id][1]);
					playerList[PlayerIndex + 1]:set_field("_AtkUpItemSecondTimer", (AtkItems[id][2] * 60));
					player:call("setEffect", 100, 110);
					if not Infinite then
						sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
						rollBack[id][1] = (rollBack[id][1] + 1);
					end
					table.insert(message, id);
				end
			end
		end
	end
	
	if playerList[PlayerIndex + 1]:get_field("_DefUpAlive") == 0 then
		for k, v in pairs(NomalInventoryListData) do
			local id = v:get_field("_ItemCount"):get_field("_Id");
			local num = v:get_field("_ItemCount"):get_field("_Num");
			
			if id == 68157923 and settings.Items.MegaArmorskin then
				if 0 < num then
					playerList[PlayerIndex + 1]:set_field("_DefUpAlive", DefItems[id][1]);
					player:call("setEffect", 100, 111);
					if not Infinite then
						sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
						rollBack[id][1] = (rollBack[id][1] + 1);
					end
					table.insert(message, id);
				end
			end
		end
		
		if playerList[PlayerIndex + 1]:get_field("_DefUpAlive") == 0 then
			for k, v in pairs(NomalInventoryListData) do
				local id = v:get_field("_ItemCount"):get_field("_Id");
				local num = v:get_field("_ItemCount"):get_field("_Num");
				
				if id == 68157922 and settings.Items.Armorskin then
					if 0 < num then
						playerList[PlayerIndex + 1]:set_field("_DefUpAlive", DefItems[id][1]);
						player:call("setEffect", 100, 111);
						if not Infinite then
							sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
							rollBack[id][1] = (rollBack[id][1] + 1);
						end
						table.insert(message, id);
					end
				end
			end
		end
	end
	
	if playerList[PlayerIndex + 1]:get_field("_DefUpBuffSecondTimer") == 0 then
		for k, v in pairs(NomalInventoryListData) do
			local id = v:get_field("_ItemCount"):get_field("_Id");
			local num = v:get_field("_ItemCount"):get_field("_Num");
			
			if id == 68157924 and settings.Items.AdamantSeed then
				if 0 < num then
					playerList[PlayerIndex + 1]:set_field("_DefUpBuffSecond", DefItems[id][1]);
					playerList[PlayerIndex + 1]:set_field("_DefUpBuffSecondTimer", (DefItems[id][2] * 60));
					player:call("setEffect", 100, 111);
					if not Infinite then
						sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
						rollBack[id][1] = (rollBack[id][1] + 1);
					end
					table.insert(message, id);
				end
			end
		end
	end
	
	if playerList[PlayerIndex + 1]:get_field("_DefUpItemSecondTimer") == 0 then
		for k, v in pairs(NomalInventoryListData) do
			local id = v:get_field("_ItemCount"):get_field("_Id");
			local num = v:get_field("_ItemCount"):get_field("_Num");
			
			if id == 68157925 and settings.Items.HardshellPowder then
				if 0 < num then
					playerList[PlayerIndex + 1]:set_field("_DefUpItemSecondTimer", DefItems[id][1]);
					playerList[PlayerIndex + 1]:set_field("_DefUpItemSecondTimer", (DefItems[id][2] * 60));
					player:call("setEffect", 100, 111);
					if not Infinite then
						sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
						rollBack[id][1] = (rollBack[id][1] + 1);
					end
					table.insert(message, id);
				end
			end
		end
	end

	if playerList[PlayerIndex + 1]:get_field("_StaminaUpBuffSecondTimer") == 0 then
		for k, v in pairs(NomalInventoryListData) do
			local id = v:get_field("_ItemCount"):get_field("_Id");
			local num = v:get_field("_ItemCount"):get_field("_Num");
			
			if id == 68157913 and settings.Items.DashJuice then
				if 0 < num then
					local stamina = playerList[PlayerIndex + 1]:get_field("_stamina");
					local staminaMax = playerList[PlayerIndex + 1]:get_field("_staminaMax");
					local StaminaBuffCage = getStaminaBuffCage();
					
					if StaminaBuffCage < (stamina + 1500) then
						stamina = StaminaBuffCage;
					else
						stamina = (stamina + 1500);
					end
					
					if StaminaBuffCage < (staminaMax + 1500) then
						staminaMax = StaminaBuffCage;
					else
						staminaMax = (staminaMax + 1500);
					end
					
					playerList[PlayerIndex + 1]:set_field("_StaminaUpBuffSecondTimer", (EtcItems[id][1]* 60));
					playerList[PlayerIndex + 1]:set_field("_stamina", stamina);
					playerList[PlayerIndex + 1]:set_field("_staminaMax", staminaMax);
					player:call("setEffect", 100, 102);
					if not Infinite then
						sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
						rollBack[id][1] = (rollBack[id][1] + 1);
					end
					table.insert(message, id);
				end
			end
		end
	end
	
	if playerList[PlayerIndex + 1]:get_field("_FishRegeneEnableTimer") == 0 then
		for k, v in pairs(NomalInventoryListData) do
			local id = v:get_field("_ItemCount"):get_field("_Id");
			local num = v:get_field("_ItemCount"):get_field("_Num");
			
			if id == 68157909 and settings.Items.GourmetFish then
				if 0 < num then
					playerList[PlayerIndex + 1]:set_field("_FishRegeneEnableTimer", (EtcItems[id][1] * 60));
					player:call("setEffect", 100, 100);
					if not Infinite then
						sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
						rollBack[id][1] = (rollBack[id][1] + 1);
					end
					table.insert(message, id);
				end
			end
		end
	end
	
	if playerList[PlayerIndex + 1]:get_field("_VitalizerTimer") == 0 then
		for k, v in pairs(NomalInventoryListData) do
			local id = v:get_field("_ItemCount"):get_field("_Id");
			local num = v:get_field("_ItemCount"):get_field("_Num");
			
			if id == 68157911 and settings.Items.Immunizer then
				if 0 < num then
					playerList[PlayerIndex + 1]:set_field("_VitalizerTimer", (EtcItems[id][1] * 60));
					player:call("setEffect", 100, 102);
					if not Infinite then
						sdk.find_type_definition("snow.data.DataShortcut"):get_method("consumeItemFromPouch"):call(nil, id, 1);
						rollBack[id][1] = (rollBack[id][1] + 1);
					end
					table.insert(message, id);
				end
			end
		end
	end
	
	message = createMessage(message)
	if message then
		if settings.showMessage then
			local chatManager = sdk.get_managed_singleton("snow.gui.ChatManager");
			chatManager:call("reqAddChatInfomation", message, 2289944406);
		end
	end
end

local function rollBackItemInit()
	for k, v in pairs(rollBack) do
		if 0 < v[1] then
			v[1] = 0;
		end
	end
end

local function rollBackItem()
	local dataManager = sdk.get_managed_singleton("snow.data.DataManager");
	for k, v in pairs(rollBack) do
		if 0 < v[1] then
			dataManager:get_field("_ItemPouch"):call("tryAddGameItem(snow.data.ContentsIdSystem.ItemId, System.Int32)", k, v[1]);
		end
	end
	resetQuestCk = false;
end

-- QuestStart
sdk.hook(sdk.find_type_definition("snow.GameCamera"):get_method("cbQuestStart"),
function(args)

end,
function(retval)
	questStart = true;
	startTime = GetTime();
	if settings.Supply then
		reSupply.excute();
	end
	return retval
end
);

-- in Village
sdk.hook(sdk.find_type_definition("snow.VillageState"):get_method("initBeforeFadeIn"),
function(args)

end,
function(retval)
	resetQuest = false;
	if resetQuestCk then
		rollBackItem();
		rollBackItemInit();
	end
	if settings.Supply then
		mySetList = reSupply.get_list();
		reSupply.initialize()
	end
	if settings.Dango then
		dangoList = autoDango.list();
		autoDango.initialize()
	end
	return retval
end
);

local function SaveSettings()
	json.dump_file(settingsPath, settings);
end

re.on_frame(function()
	if questStart and settings.start then
		if GetTime() - startTime > 2 then
			buff_init();
			buff_start();
			questStart = false;
			timeCk = true;
		end
	end

	local PlayerManager = sdk.get_managed_singleton("snow.player.PlayerManager");
	if PlayerManager then
	local masterPlayer = PlayerManager:call("findMasterPlayer");
		if masterPlayer then
			local mBehaviortree = masterPlayer:call("get_GameObject"):call("getComponent(System.Type)",sdk.typeof("via.behaviortree.BehaviorTree"));
			local curNodeID = mBehaviortree:call("getCurrentNodeID", 0);
			local players = PlayerManager:get_field("PlayerList");
			local playerId = PlayerManager:call("getMasterPlayerID");

			local currentTime = os.time()

			if #players > playerId then
				local player = players[playerId];
				if player then
					local playerType = player:get_type_definition():get_full_name();
					local playerList = PlayerManager:get_field("<PlayerData>k__BackingField"):get_elements();
					local vital = playerList[playerId + 1]:get_field("_r_Vital");

					if vital == 0 then
						death = true;
					end
					
					if playerType ~= "snow.player.PlayerLobbyBase" then
						if curNodeID == 767487127 and check and settings.pose then
							buff_init();
							buff_start();
							check = false;
							timeCk = true;
						end

						if curNodeID == 328531840  and settings.miao then
							if currentTime - lastResupplyTime > resupplyDelay then
								if findSupply then
									reSupply.excute()
								end
								lastResupplyTime = currentTime
							end
						end

						if curNodeID ~= 767487127 and not check then
							check = true;
						end
						

						if death and curNodeID == 4143981713 then
							death = false;
							if settings.maoSupply and findSupply then
								reSupply.excute();
							end
							if settings.maoDango and findDango then
								autoDango.excute();
							end
							if settings.maoBuff then
								buff_init();
								buff_start();
								timeCk = true;
							end
						end

						if timeCk and check and settings.auto and not endQuest and not death then
							buffTimeCk();
						end
						
						if resetQuest then
							resetQuestCk = true;
							resetQuest = false;
						end
					end
				end
			end
		end
	end
end);

-- Event callback hook for behaviour updates
re.on_pre_application_entry("UpdateBehavior", function() -- unnamed/inline function definition
	local questManager = sdk.get_managed_singleton("snow.QuestManager");
    if not questManager then
        questManager = sdk.get_managed_singleton("snow.QuestManager");
        if not questManager then
            return nil
        end
    end

    -- getting Quest End state
    -- 0: still in quest, 1: ending countdown, 8: ending animation, 16: quest over
    local endFlow = questManager:get_field("_EndFlow");
	local questStatus = questManager:get_field("_QuestStatus");

    if endFlow > 0 then
        endQuest = true;
		timeCk = false;
		if questStatus == 5 and not resetQuestCk then
			resetQuest = true;
		end
    else
        endQuest = false;
    end
end)

re.on_draw_ui(function()
    if imgui.tree_node("自动buff") then

		local changed = false;
        local config_changed = false;

        changed, settings.showMessage = imgui.checkbox(
            "显示提示", settings.showMessage);
        config_changed = config_changed or changed;

		changed, settings.Supply = imgui.checkbox(
            "自动补给", settings.Supply);
        config_changed = config_changed or changed;

		if settings.Supply then
			reSupply.initialize()
			reSupply.itemui()
		end

		if not settings.noDango then
				autoDango.initialize()
				autoDango.dangoui()
		end
		

		if imgui.tree_node("功能选择") then
			changed, settings.start = imgui.checkbox(
				"任务开始时上buff", settings.start);
			config_changed = config_changed or changed;

			changed, settings.pose = imgui.checkbox(
				"决胜姿势2(补BUFF)", settings.pose);
			config_changed = config_changed or changed;

			changed, settings.miao = imgui.checkbox(
				"喵喵乞讨(补道具)", settings.miao);
			config_changed = config_changed or changed;

			if settings.start or settings.pose then
				changed, settings.auto = imgui.checkbox(
					"buff结束时自动续接", settings.auto);
				config_changed = config_changed or changed;
			imgui.text("猫车功能:猫车起身1秒后再动方向，否则功能概率生效")
			changed, settings.maoBuff = imgui.checkbox(
				"猫车后自动补buff", settings.maoBuff);
			config_changed = config_changed or changed;

			changed, settings.maoSupply = imgui.checkbox(
				"猫车后自动补给", settings.maoSupply);
			config_changed = config_changed or changed;

			changed, settings.maoDango = imgui.checkbox(
				"猫车后自动吃团子（需要启用自动吃团子）", settings.maoDango);
			config_changed = config_changed or changed;
			imgui.tree_pop();
			end
		end
		
        
        if imgui.tree_node("选择自动buff") then
            changed, settings.Items.MegaDemondrug = imgui.checkbox(
                "大鬼人药", settings.Items.MegaDemondrug);
            config_changed = config_changed or changed;
            
            changed, settings.Items.Demondrug = imgui.checkbox(
                "鬼人药", settings.Items.Demondrug);
            config_changed = config_changed or changed;
            
            changed, settings.Items.MightSeed = imgui.checkbox(
                "力量种子", settings.Items.MightSeed);
            config_changed = config_changed or changed;
            
            changed, settings.Items.DemonPowder = imgui.checkbox(
                "鬼人粉尘", settings.Items.DemonPowder);
            config_changed = config_changed or changed;
            
			changed, settings.Items.MegaArmorskin = imgui.checkbox(
				"大硬化药", settings.Items.MegaArmorskin);
			config_changed = config_changed or changed;
			
			changed, settings.Items.Armorskin = imgui.checkbox(
				"硬化药", settings.Items.Armorskin);
			config_changed = config_changed or changed;
			
            changed, settings.Items.AdamantSeed = imgui.checkbox(
                "忍耐种子", settings.Items.AdamantSeed);
            config_changed = config_changed or changed;
            
            changed, settings.Items.HardshellPowder = imgui.checkbox(
                "硬化粉尘", settings.Items.HardshellPowder);
            config_changed = config_changed or changed;
            
            changed, settings.Items.DashJuice = imgui.checkbox(
                "强走药", settings.Items.DashJuice);
            config_changed = config_changed or changed;
            
            changed, settings.Items.GourmetFish = imgui.checkbox(
                "美味鱼", settings.Items.GourmetFish);
            config_changed = config_changed or changed;
            
            changed, settings.Items.Immunizer = imgui.checkbox(
                "活力剂", settings.Items.Immunizer);
            config_changed = config_changed or changed;
            
            imgui.tree_pop();
        end

        if config_changed then
            SaveSettings();
        end

        imgui.tree_pop();
    end
end)
