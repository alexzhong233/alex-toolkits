
local settings = {
	nestEnable = true;
	maxStock = 5;
	shipEnable = true;
	talkEnable = true;
}

local npcList = {
    -- 炎火村（原カムラ）
    [1] = true,  -- 村长普贤（フゲン）
    [3] = true,  -- 杂货店阳炎（カゲロウ）
    [4] = true,  -- 茶屋艾草（ヨモギ）
    [38] = true, -- 公会经纪人倪泰（ゴコク，官方译为倪泰）
    [67] = true, -- 随从广场管理冬弥（シルベ，官方译为冬弥）
    -- 埃尔迦德（原エルガド）
    [77] = true, -- 提督加雷亚斯（ガレアス）
    [78] = true, -- 研究员巴哈里（バハリ）
    [85] = true, -- 出张随从窗口慈（ナギ，官方译为慈）
    [86] = true, -- 杂货店胧（オボロ）
    [87] = true, -- 茶屋小豆（アズキ）
    [106] = true -- 水手皮加尔（ピンガル，官方译为皮加尔）
}

local elgadoMap = {[6]=true, [7]=true}
local kamuraMap = {[0]=true, [1]=true, [2]=true, [3]=true, [4]=true}

local itemBoxId = 65536
local resultAll = 0
local resultSome = 1
local resultFull = 2
local resultMax = 3

local ctorActivated = false
local npcTalkMessageList = {}

local maxTypeOver = 1

-- local function autoCollect(retval)
-- 	autoPickNest(retval)
-- 	autoArgosy(retval)
-- 	talkHandler(retval)
-- end

local function autoPickNest(retval)
	if not settings.nestEnable then
		return
	end

	local villageAreaManager = sdk.get_managed_singleton("snow.VillageAreaManager")

	if not villageAreaManager then
		return
	end

	local villageNum = villageAreaManager:call("get__CurrentAreaNo")

	local owlNestManagerSingleton = sdk.get_managed_singleton("snow.progress.ProgressOwlNestManager")
	local progressOwlNestSaveData = owlNestManagerSingleton:call("get_SaveData")

	if not owlNestManagerSingleton or not progressOwlNestSaveData then
		return
	end

	local kamuraCount = progressOwlNestSaveData:get_field("_StackCount")
	local elgadoCount = progressOwlNestSaveData:get_field("_StackCount2")

	if kamuraCount >= settings.maxStock then
		villageAreaManager:call("set__CurrentAreaNo", 2)
		owlNestManagerSingleton:supply()
	end

	if elgadoCount >= settings.maxStock then
		villageAreaManager:call("set__CurrentAreaNo", 6)
		owlNestManagerSingleton:supply()
	end

	if villageNum ~= villageAreaManager:call("get__CurrentAreaNo") then
		villageAreaManager:call("set__CurrentAreaNo", villageNum)
	end
end

local function autoArgosy(retval)
	if not settings.shipEnable then
		return
	end

    local tradeFunc = sdk.get_managed_singleton("snow.facility.TradeCenterFacility"):call("get_TradeFunc")
    local tradeOrderList = tradeFunc:call("get_TradeOrderList")
    local dataManager = sdk.get_managed_singleton("snow.data.DataManager")
    local chatManager = sdk.get_managed_singleton("snow.gui.ChatManager")
    local villagePoint = dataManager:call("getVillagePoint")

	if not tradeFunc or not tradeOrderList or not dataManager or not chatManager or not villagePoint then return end

    local argosyItems = {}
    local itemBoxResults = {}
    for i = 0, #tradeOrderList - 1 do
        local tradeOrder = tradeOrderList[i]
        local inventoryList = tradeOrder:call("get_InventoryList")
        local negotiationCount = tradeOrder:call("get_NegotiationCount")

        if negotiationCount == 1 then
            local negotiationData = tradeFunc:call("getNegotiationData", tradeOrder:call("get_NegotiationType"))
            local negotiationCost = negotiationData:call("get_Cost")
            
            if villagePoint:call("get_Point") >= negotiationCost then
                tradeOrder:call("setNegotiationCount", negotiationCount + negotiationData:call("get_Count"))
                villagePoint:call("subPoint", negotiationCost)
            end
        end
    
        for j = 0, #inventoryList - 1 do
            local inventory = inventoryList[j]

            if inventory:call("isEmpty") == false then
                local itemId = inventory:call("get_ItemId")
                local count = inventory:call("get_Count")
                if argosyItems[itemId] ~= nil then
                    argosyItems[itemId] = argosyItems[itemId] + count
                else
                    argosyItems[itemId] = count
                end

                local sendResult = inventory:call("sendInventory(snow.data.ItemInventoryData, snow.data.InventoryData.InventoryType)", inventory, itemBoxId)
                itemBoxResults[itemId] = sendResult

                if sendResult ~= resultAll then
                    dataManager:call("trySellGameItem(snow.data.ItemInventoryData, System.UInt32)", inventory, inventory:call("get_Count"))
                end
            end
        end
        tradeOrder:call("initialize")
    end

    for i, v in pairs(argosyItems) do
        if v ~= 0 then
            local sendResult = itemBoxResults[i]
            local maxType = sendResult
            if sendResult == resultMax or sendResult == resultSome then
                maxType = maxTypeOver
            end
            chatManager:call("reqAddChatItemInfo(snow.data.ContentsIdSystem.ItemId, System.Int32, snow.gui.ChatManager.ItemMaxType, System.Boolean)", i, v, maxType, 0)
        end
    end
end

local function getTalkTargetCtor(args)
    ctorActivated = true
    if settings.talkEnable then
        local self = sdk.to_managed_object(args[2]) -- self
        if self ~= nil then
            if sdk.is_managed_object(self) then
                table.insert(npcTalkMessageList, self)
            end
        end
    end
end

local function getTalkTarget(args)
    if settings.talkEnable and not ctorActivated then
        local self = sdk.to_managed_object(args[2]) -- self
        if self ~= nil then
            local npcId = self:call("get_NpcId")
            if npcList[npcId] then
                if sdk.is_managed_object(self) and not npcTalkMessageList[npcId] then
                    npcTalkMessageList[npcId] = self
                end
            end
        end
    end
    return sdk.PreHookResult.CALL_ORIGINAL
end

local function talkAction(npcTalkMessageCtrl)
    npcTalkMessageCtrl:call("resetTalkDispName")
    npcTalkMessageCtrl:call("executeTalkAction")
    npcTalkMessageCtrl:call("set_DetermineSpeechBalloonMessage", nil)
    npcTalkMessageCtrl:call("set_SpeechBalloonAttr", nil)
end

local function talkHandler(retval)
    if settings.talkEnable then
        if npcTalkMessageList ~= nil then
            if ctorActivated then
                for i, v in pairs(npcTalkMessageList) do
                    if sdk.is_managed_object(v) then
                        local npcId = v:call("get_NpcId")
                        if npcList[npcId] then
                            talkAction(v)
                        end
                    end
                end
                ctorActivated = false
            else
                for i, v in pairs(npcTalkMessageList) do
                    talkAction(v)
                end
            end
            npcTalkMessageList = {}
        end
    end
    return retval
end

local function SaveSettings()
	json.dump_file("Auo_Collect.json", settings)
end

local function LoadSettings()
	local loadedSettings = json.load_file("Auo_Collect.json");
	if loadedSettings then
		settings = loadedSettings;
	end

	if not settings.nestEnable then settings.nestEnable = true end
	if not settings.maxStock then settings.maxStock = 5 end
	if not settings.shipEnable then settings.shipEnable = true end
	if not settings.talkEnable then settings.talkEnable = true end
end

re.on_draw_ui(function()
	local changed = false;

	if imgui.tree_node("自动收菜") then

		changed, settings.nestEnable = imgui.checkbox("自动福木兔窝收菜", settings.nestEnable);
		changed, settings.maxStock = imgui.slider_int("福木兔窝收菜时窝内物品数量", settings.maxStock, 1, 5);
		changed, settings.shipEnable = imgui.checkbox("自动潜水艇收菜", settings.shipEnable);
		changed, settings.talkEnable = imgui.checkbox("自动与村民交谈", settings.talkEnable);
		imgui.tree_pop()
	end
end)

re.on_config_save(function()
	SaveSettings()
end)

LoadSettings()

-- sdk.hook(sdk.find_type_definition("snow.VillageMapManager"):get_method("getCurrentMapNo"),
-- 	nil,
-- 	autoCollect)
sdk.hook(sdk.find_type_definition("snow.VillageMapManager"):get_method("getCurrentMapNo"),
	nil,
	autoPickNest)

sdk.hook(sdk.find_type_definition("snow.VillageMapManager"):get_method("getCurrentMapNo"),
	nil,
	autoArgosy)

sdk.hook(sdk.find_type_definition("snow.VillageMapManager"):get_method("getCurrentMapNo"),
	nil,
	talkHandler)
	
sdk.hook(sdk.find_type_definition("snow.npc.NpcTalkMessageCtrl"):get_method(".ctor"), getTalkTargetCtor, nil)

sdk.hook(sdk.find_type_definition("snow.npc.NpcTalkMessageCtrl"):get_method("start"), getTalkTarget, nil)

sdk.hook(sdk.find_type_definition("snow.npc.NpcTalkMessageCtrl"):get_method("onLoad"), getTalkTarget, nil)