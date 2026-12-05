local reSupply = {}

-- 配置
local settings = {
    SelectedSetNo = 1
}

-- 配置文件路径
local config_file_name = "itemSetAutoResupply.json"

-- 数据管理器
local DataManager = nil
local SystemDataManager = nil

-- 物品套装列表
local mySetList = {}

-- 初始化函数
local function goinit()
    DataManager = sdk.get_managed_singleton("snow.data.DataManager")
    SystemDataManager = sdk.get_managed_singleton("snow.data.SystemDataManager")
end

-- 保存配置
local function save_config()
    json.dump_file(config_file_name, settings)
end

-- 加载配置
local function load_config()
    local loaded_config = json.load_file(config_file_name)
    if loaded_config then
        settings = loaded_config
    else
        save_config()
    end
end

-- 获取物品套装列表
local function get_item_set_list()
    mySetList = {}
    if DataManager then
        local dataList = DataManager:get_field("_ItemMySet"):get_field("_MySetList"):get_field("mItems"):get_elements()
        if dataList then
            for index, playerItemPounchMySetData in ipairs(dataList) do
                if playerItemPounchMySetData then
                    local mySetName = playerItemPounchMySetData:get_field("_Name")
                    if mySetName ~= "" then
                        table.insert(mySetList, string.format("%d-%s", index, mySetName))
                    end
                end
            end
        end
    end
end

-- 设置物品套装
local function set_item_set(setNo)
    if not DataManager or not SystemDataManager then return end

    local mySet = DataManager:get_field("_ItemMySet")
    local CustomShortcutSystem = SystemDataManager:get_field("_CustomShortcutSystem")
    local UsingPaletteSetNo = CustomShortcutSystem:get_field("<UsingPaletteSetNo>k__BackingField")
    
    mySet:call("applyItemMySet", setNo - 1)
    local playerItemPounchMySetData = mySet:call("getData", setNo - 1)
    local paletteSetIndex = playerItemPounchMySetData:call("get_PaletteSetIndex"):get_field("_Value")
    UsingPaletteSetNo[0] = paletteSetIndex

    local setName = playerItemPounchMySetData:get_field("_Name")
    local isEnough = playerItemPounchMySetData:call("isEnoughItem")
    
    local ChatManager = sdk.get_managed_singleton("snow.gui.ChatManager")
    ChatManager:call("reqAddChatInfomation", string.format("<COL YEL>道具自动补给: </COL>%d - %s", setNo, setName), true and 2289944406 or 0)
    if not isEnough then
        ChatManager:call("reqAddChatInfomation", string.format("<COL YEL>道具不足: </COL>%d - %s", setNo, setName), true and 2289944406 or 0)
    end
end

-- 执行补给
function reSupply.excute()
    set_item_set(settings.SelectedSetNo)
end

-- 获取物品套装列表
function reSupply.get_list()
    get_item_set_list()
    return mySetList
end

-- 设置选项
function reSupply.set_option(val)
    settings.SelectedSetNo = tonumber(val:match("^(%d+)"))
    save_config()
end

function reSupply.itemui()
    if imgui.tree_node("道具选项") then
        local changed = false
        local current_set = mySetList[tonumber(settings.SelectedSetNo)]
        if current_set then
            imgui.text("道具名称: " .. current_set:match("^%d+%-(.+)$"))
        else
            imgui.text("道具名称: 未知（请检查是否有道具组合）")
        end
        imgui.text("道具序列:" )
        imgui.same_line()
        if imgui.button("-") and tonumber(settings.SelectedSetNo) > 1 then
            settings.SelectedSetNo = tonumber(settings.SelectedSetNo) - 1
            changed = true
        end
        imgui.same_line()
        imgui.text(tostring(settings.SelectedSetNo))
        imgui.same_line()
        if imgui.button("+") and tonumber(settings.SelectedSetNo) < #mySetList then
            settings.SelectedSetNo = tonumber(settings.SelectedSetNo) + 1
            changed = true
        end
        

        imgui.same_line()
        if imgui.button("立即补充") then
            reSupply.excute()
        end
        
        if changed then
            save_config()
        end
        
        imgui.tree_pop()
    end
end


function reSupply.initialize()
    -- 初始化框架
    goinit()
    load_config()
    get_item_set_list()
end


return reSupply
