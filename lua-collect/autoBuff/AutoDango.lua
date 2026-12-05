-- 全局变量初始化
local allManagersRetrieved = false
local dangoList = {}
local gm = {}
local settings = {}
local autoDangoRq = {}

-- 定义游戏管理器
local gameManagers = {
    FacilityDataManager = "snow.data.FacilityDataManager",
    ProgressManager = "snow.progress.ProgressManager",
    PlayerManager = "snow.player.PlayerManager",
    ChatManager = "snow.gui.ChatManager",
    ContentsIdDataManager = "snow.data.ContentsIdDataManager",
    QuestManager = "snow.QuestManager"
}

-- 创建数据快捷方式实例
local DataShortcut = sdk.create_instance("snow.data.DataShortcut", true):add_ref()

-- 订单状态
local isOrdering = false

-- 加载设置并确保所有设置都存在
local function loadAndEnsureSettings()
    local loadedSettings = json.load_file("AutoDangoSettings.json") or {}
    local defaultSettings = {
        Enabled = true,
        Sounds = true,
        UseVoucher = true,
        UseHoppingSkewers = true,
        Points = true,
        EnableNotification = true,
        CurrentSet = 1
    }

    for key, defaultValue in pairs(defaultSettings) do
        if loadedSettings[key] == nil then
            loadedSettings[key] = defaultValue
        end
    end

    json.dump_file("AutoDangoSettings.json", loadedSettings)
    return loadedSettings
end

-- 获取增益笼数据
local function getBuffCage()
    local EquipDataManager = sdk.get_managed_singleton("snow.data.EquipDataManager")
    local ContentsIdDataManager = sdk.get_managed_singleton("snow.data.ContentsIdDataManager")
    local EquipList = EquipDataManager:get_field("<EquipDataList>k__BackingField"):get_elements()
    local buffCage = ContentsIdDataManager:get_field("_NormalData")
    local buffCageList = buffCage:get_field("_BaseUserData"):get_field("_Param"):get_elements()
    local getLvBuffCageData = EquipList[8]:call("getLvBuffCageData")
    local id = getLvBuffCageData:call("get_Id")
    
    for _, data in pairs(buffCageList) do
        if id == data:get_field("_Id") then
            local buffLimit = data:get_field("_StatusBuffLimit"):get_elements()
            return {
                vital = buffLimit[1]:get_field("mValue") + 150,
                stamina = (buffLimit[2]:get_field("mValue") + 150) * 30
            }
        end
    end
    
    return {vital = 150, stamina = 4500}  -- 默认值
end

-- 创建订单
local function CreateOrder(setID)
    local Kitchen = gm.FacilityDataManager.d:call("get_Kitchen")
    if not Kitchen then return end
    Kitchen = Kitchen:call("get_MealFunc")
    if not Kitchen then return end
    return Kitchen:call("get_MySetDataList"):call("get_Item", setID - 1)
end

-- 外卖点餐
local function OrderFood(order)
    if not settings.Enabled then return end
    local Kitchen = gm.FacilityDataManager.d:call("get_Kitchen")
    if not Kitchen then return end
    Kitchen = Kitchen:call("get_MealFunc")
    if not Kitchen then return end
    
    Kitchen:call("resetDailyDango")
    if Kitchen:get_field("_AvailableWaitTimer") > 0.0 then return end
    
    if order:call("get__DangoId"):call("get_Item", 0) == 65 then
        gm.ChatManager.d:call("reqAddChatInfomation", "<COL RED>你没有在美团小程序下单</COL>", settings.Sounds and 2412657311 or 0)
        return
    end
    
    local facilityLevel = Kitchen:call("get_FacilityLv")
    local Vouchers = gm.ContentsIdDataManager.d:call("getItemData", 0x410007c)
    local VoucherCount = Vouchers:call("getCountInBox")
    Kitchen:set_field("_MealTicketFlag", settings.UseVoucher and VoucherCount > 0)
    order:set_field("IsSpecialSkewer", settings.UseHoppingSkewers)
    
    isOrdering = true
    Kitchen:call("order", order, settings.Points and 1 or 0, facilityLevel)
    isOrdering = false
    
    local Player = gm.PlayerManager.d:call("findMasterPlayer")
    local PlayerData = Player:get_field("_refPlayerData")
    local buffCage = getBuffCage()
    
    PlayerData:set_field("_vitalMax", math.min(PlayerData:get_field("_vitalMax") + 50, buffCage.vital))
    PlayerData:set_field("_staminaMax", math.min(PlayerData:get_field("_staminaMax") + 1500, buffCage.stamina))
    
    local OrderName = order:call("get_OrderName")
    local PlayerSkillData = Player:get_field("_refPlayerSkillList"):call("get_KitchenSkillData")
    
    local enableDango = false
    local Message = "<COL YEL>美团外卖自动点餐：</COL>" .. OrderName .. 
                    (settings.UseVoucher and (VoucherCount > 0 and ("<COL YEL>\n使用达人团子券 (剩余 " .. VoucherCount .. " 张)") or "，但你已用完团子券") or "") .. 
                    "。\n激活的技能：</COL>"
    
    for _, v in pairs(PlayerSkillData:get_elements()) do
        local skillId = v:get_field("_SkillId")
        if skillId ~= 0 then
            enableDango = true
            Message = Message .. "\n" .. DataShortcut:call("getName(snow.data.DataDef.PlKitchenSkillId)", skillId) ..
                      (settings.UseHoppingSkewers and (" <COL YEL>(等级 " .. v:get_field("_SkillLv") .. ")</COL>") or "")
        end
    end
    
    if not enableDango then
        return OrderFood(CreateOrder(settings.CurrentSet))
    end
    
    Message = Message .. (settings.UseHoppingSkewers and "\n<COL YEL>(使用签子)</COL>" or "")

    if settings.EnableNotification then
        gm.ChatManager.d:call("reqAddChatInfomation", Message, settings.Sounds and 2289944406 or 0)
    end

    Kitchen:set_field("_AvailableWaitTimer", Kitchen:call("get_WaitTime"))
end

-- 字符串分割函数
local function stringSplit(str, delimiter)
    local result = {}
    for match in (str .. delimiter):gmatch("(.-)" .. delimiter) do
        table.insert(result, match)
    end
    return result
end

-- 获取团子列表数据
local function dangoListData()
    local list = {}
    if gm.FacilityDataManager.d then
        local Kitchen = gm.FacilityDataManager.d:call("get_Kitchen")
        if Kitchen then
            Kitchen = Kitchen:call("get_MealFunc")
            if Kitchen then
                for index = 1, 32 do
                    local orderName = Kitchen:call("get_MySetDataList"):call("get_Item", index - 1):call("get_OrderName")
                    if orderName ~= "― ― ― ― ― ― ― ―" then
                        table.insert(list, tostring(index) .. "-" .. orderName)
                    end
                end
            end
        end    
    end
    return list
end

-- 初始化
function autoDangoRq.initialize()
    -- 获取游戏管理器实例
    for name, path in pairs(gameManagers) do
        gm[name] = {n = path, d = sdk.get_managed_singleton(path)}
    end
    
    -- 加载设置
    settings = loadAndEnsureSettings()
    
    -- 钩子函数：允许订单
    sdk.hook(
        sdk.find_type_definition("snow.facility.MealOrderData"):get_method("canOrder"),
        function() end,
        function(ret)
            if isOrdering then 
                local bool = sdk.create_instance("System.Boolean"):add_ref()
                bool:set_field("mValue", true)
                ret = sdk.to_ptr(bool) 
            end
            return ret 
        end
    )
    
    -- 钩子函数：初始化前淡入
    sdk.hook(
        sdk.find_type_definition("snow.VillageState"):get_method("initBeforeFadeIn"),
        function() end,
        function(retval)
            dangoList = dangoListData()
            return retval
        end
    )
    
    -- 钩子函数：任务激活时自动点餐
    sdk.hook(
        sdk.find_type_definition("snow.QuestManager"):get_method("questActivate(snow.LobbyManager.QuestIdentifier)"),
        function()
            OrderFood(CreateOrder(settings.CurrentSet))
        end
    )
end

-- 自动团子请求：执行
function autoDangoRq.excute()
    OrderFood(CreateOrder(settings.CurrentSet))
end

-- 自动团子请求：获取列表
function autoDangoRq.list()
    return dangoListData()
end

-- 自动团子请求：设置选项
function autoDangoRq.option(val)
    settings.CurrentSet = tonumber(stringSplit(dangoList[val], "-")[1])
    json.dump_file("AutoDangoSettings.json", settings)
end

-- 保存配置
re.on_config_save(function()
    json.dump_file("AutoDangoSettings.json", settings)
end)

function autoDangoRq.dangoui()
    if imgui.tree_node("团子选项") then
        local dangoList = dangoListData()
        local current_set = settings.CurrentSet
        local current_dango_set = dangoList[settings.CurrentSet]
        if current_dango_set then
            local dango_set_name = current_dango_set:match("^%d+%-(.+)$")
            imgui.text("套餐名称: " .. dango_set_name)
        else
            imgui.text("套餐名称: 未知（请检查是否有保存团子套餐）")
        end
        imgui.text("团子套餐:")
        imgui.same_line()
        if imgui.button("-") and current_set > 1 then
            settings.CurrentSet = current_set - 1
            config_changed = true
        end
        imgui.same_line()
        imgui.text(tostring(current_set))
        imgui.same_line()
        if imgui.button("+") and current_set < #dangoList then
            settings.CurrentSet = current_set + 1
            config_changed = true
        end
        

        imgui.same_line()
        if imgui.button("立即吃团子") then
            autoDangoRq.excute()
        end
        imgui.tree_pop()
    end

    if imgui.tree_node("团子功能配置") then
        local changed = false
        local config_changed = false

        changed, settings.Enabled = imgui.checkbox("启用自动吃团子", settings.Enabled)
        config_changed = config_changed or changed

        changed, settings.Sounds = imgui.checkbox("启用音效", settings.Sounds)
        config_changed = config_changed or changed

        changed, settings.UseVoucher = imgui.checkbox("使用团子券", settings.UseVoucher)
        config_changed = config_changed or changed

        changed, settings.UseHoppingSkewers = imgui.checkbox("使用跳跃串", settings.UseHoppingSkewers)
        config_changed = config_changed or changed

        changed, settings.Points = imgui.checkbox("使用点数", settings.Points)
        config_changed = config_changed or changed
        imgui.tree_pop()  
    end

    if config_changed then
        json.dump_file("AutoDangoSettings.json", settings)
    end
end


-- 初始化
autoDangoRq.initialize()

return autoDangoRq
