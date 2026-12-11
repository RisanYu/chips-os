#!/usr/bin/env python3
"""Patch ace_engine ContainerModal to support Smartisan-style window button habits.

Property: persist.smartisan.window.buttons = "mac" | "windows" (default windows).
mac  -> red/yellow/green circles at the top-left (close, minimize, maximize).
windows -> original right-aligned controls.
"""
import os
import sys

ACE = "foundation/arkui/ace_engine"
MARK = "IsMacWindowButtons"


def read(path):
    with open(path, "r", encoding="utf-8") as f:
        return f.read()


def write(path, text):
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def replace_once(path, old, new):
    text = read(path)
    count = text.count(old)
    if count != 1:
        raise RuntimeError(f"{path}: expected 1 occurrence, found {count}\n---\n{old[:200]}")
    write(path, text.replace(old, new, 1))


def patch_tree(root):
    base = os.path.join(root, ACE)
    cm = os.path.join(base, "frameworks/core/components_ng/pattern/container_modal")

    # ---- 1. SystemProperties API ----
    header = os.path.join(base, "frameworks/base/utils/system_properties.h")
    if MARK not in read(header):
        replace_once(header,
                     "    static bool GetTitleStyleEnabled();\n",
                     "    static bool GetTitleStyleEnabled();\n\n    static bool IsMacWindowButtons();\n")

    pattern_header = os.path.join(cm, "container_modal_pattern.h")
    if "GetChildAtIndex(originIndex);\n    }\n" in read(pattern_header):
        replace_once(pattern_header,
                     "    virtual RefPtr<UINode> GetTitleItemByIndex(const RefPtr<FrameNode>& controlButtonsNode, int32_t originIndex)\n    {\n        return controlButtonsNode->GetChildAtIndex(originIndex);\n    }\n",
                     "    virtual RefPtr<UINode> GetTitleItemByIndex(const RefPtr<FrameNode>& controlButtonsNode, int32_t originIndex);\n")

    # ---- 2. OHOS adapter implementation ----
    osal = os.path.join(base, "adapter/ohos/osal/system_properties.cpp")
    if MARK not in read(osal):
        replace_once(osal,
                     "bool SystemProperties::GetTitleStyleEnabled()\n"
                     "{\n"
                     "    return system::GetBoolParameter(\"persist.ace.title.style.enabled\", false);\n"
                     "}\n",
                     "bool SystemProperties::GetTitleStyleEnabled()\n"
                     "{\n"
                     "    return system::GetBoolParameter(\"persist.ace.title.style.enabled\", false);\n"
                     "}\n\n"
                     "bool SystemProperties::IsMacWindowButtons()\n"
                     "{\n"
                     "    return system::GetParameter(\"persist.smartisan.window.buttons\", \"windows\") == \"mac\";\n"
                     "}\n")

    # ---- 3. preview adapter stub ----
    preview = os.path.join(base, "adapter/preview/osal/system_properties.cpp")
    if MARK not in read(preview):
        replace_once(preview,
                     "bool SystemProperties::GetTitleStyleEnabled()\n"
                     "{\n"
                     "    return false;\n"
                     "}\n",
                     "bool SystemProperties::GetTitleStyleEnabled()\n"
                     "{\n"
                     "    return false;\n"
                     "}\n\n"
                     "bool SystemProperties::IsMacWindowButtons()\n"
                     "{\n"
                     "    return false;\n"
                     "}\n")

    # ---- 4. mac constants ----
    constants = os.path.join(base, "frameworks/core/components/container_modal/container_modal_constants.h")
    if "MAC_TITLE_BUTTON_SIZE" not in read(constants):
        replace_once(constants,
                     "const Color TITLE_BUTTON_CLICKED_COLOR = Color(0x33000000);\n",
                     "const Color TITLE_BUTTON_CLICKED_COLOR = Color(0x33000000);\n"
                     "const Dimension MAC_TITLE_BUTTON_SIZE = 14.0_vp;\n"
                     "const Dimension MAC_TITLE_ELEMENT_MARGIN_HORIZONTAL = 8.0_vp;\n"
                     "const Dimension MAC_TITLE_PADDING_START = 16.0_vp;\n"
                     "const Color MAC_TITLE_CLOSE_COLOR = Color(0xffff5f57);\n"
                     "const Color MAC_TITLE_MIN_COLOR = Color(0xfffebc2e);\n"
                     "const Color MAC_TITLE_MAX_COLOR = Color(0xff28c840);\n")

    # ---- 5. base control button ----
    view = os.path.join(cm, "container_modal_view.cpp")
    text = read(view)
    if MARK not in text:
        if "base/utils/system_properties.h" not in text:
            replace_once(view,
                         "#include \"core/components_ng/pattern/container_modal/container_modal_view.h\"\n",
                         "#include \"core/components_ng/pattern/container_modal/container_modal_view.h\"\n\n"
                         "#include \"base/utils/system_properties.h\"\n")
        replace_once(view,
                     "    buttonLayoutProperty->UpdateType(ButtonType::CIRCLE);\n"
                     "    buttonLayoutProperty->UpdateUserDefinedIdealSize(\n"
                     "        CalcSize(CalcLength(TITLE_BUTTON_SIZE), CalcLength(TITLE_BUTTON_SIZE)));\n"
                     "\n"
                     "    MarginProperty margin;\n"
                     "    margin.right = CalcLength(isCloseButton ? TITLE_PADDING_END : TITLE_ELEMENT_MARGIN_HORIZONTAL);\n",
                     "    buttonLayoutProperty->UpdateType(ButtonType::CIRCLE);\n"
                     "    bool macButtons = SystemProperties::IsMacWindowButtons();\n"
                     "    buttonLayoutProperty->UpdateUserDefinedIdealSize(\n"
                     "        CalcSize(CalcLength(macButtons ? MAC_TITLE_BUTTON_SIZE : TITLE_BUTTON_SIZE),\n"
                     "            CalcLength(macButtons ? MAC_TITLE_BUTTON_SIZE : TITLE_BUTTON_SIZE)));\n"
                     "\n"
                     "    MarginProperty margin;\n"
                     "    margin.right = CalcLength(macButtons ? MAC_TITLE_ELEMENT_MARGIN_HORIZONTAL :\n"
                     "        (isCloseButton ? TITLE_PADDING_END : TITLE_ELEMENT_MARGIN_HORIZONTAL));\n")
        replace_once(view,
                     "    renderContext->UpdateBackgroundColor(TITLE_BUTTON_BACKGROUND_COLOR);\n"
                     "\n"
                     "    auto buttonPattern = DynamicCast<ButtonPattern>(buttonNode->GetPattern());\n",
                     "    renderContext->UpdateBackgroundColor(TITLE_BUTTON_BACKGROUND_COLOR);\n"
                     "    if (SystemProperties::IsMacWindowButtons()) {\n"
                     "        Color macColor = MAC_TITLE_MAX_COLOR;\n"
                     "        if (icon == InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_CLOSE ||\n"
                     "            icon == InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_DEFOCUS_CLOSE) {\n"
                     "            macColor = MAC_TITLE_CLOSE_COLOR;\n"
                     "        } else if (icon == InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_MINIMIZE ||\n"
                     "            icon == InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_DEFOCUS_MINIMIZE) {\n"
                     "            macColor = MAC_TITLE_MIN_COLOR;\n"
                     "        }\n"
                     "        renderContext->UpdateBackgroundColor(macColor);\n"
                     "        auto imageRenderContext = imageIcon->GetRenderContext();\n"
                     "        if (imageRenderContext) {\n"
                     "            imageRenderContext->UpdateOpacity(0.0f);\n"
                     "        }\n"
                     "    }\n"
                     "\n"
                     "    auto buttonPattern = DynamicCast<ButtonPattern>(buttonNode->GetPattern());\n")
        old_add = (
            "    // add leftSplit / maxRecover / minimize / close button\n"
            "    controlButtonsRow->AddChild(BuildControlButton(InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_SPLIT_LEFT,\n"
            "        [wk = WeakClaim(RawPtr(windowManager))](GestureEvent& info) {\n"
            "            auto windowManager = wk.Upgrade();\n"
            "            CHECK_NULL_VOID(windowManager);\n"
            "            LOGI(\"left split button clicked\");\n"
            "            windowManager->FireWindowSplitCallBack();\n"
            "        }));\n"
            "    controlButtonsRow->AddChild(BuildControlButton(InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_MAXIMIZE,\n"
            "        [wk = WeakClaim(RawPtr(windowManager))](GestureEvent& info) {\n"
            "            auto windowManager = wk.Upgrade();\n"
            "            CHECK_NULL_VOID(windowManager);\n"
            "            auto mode = windowManager->GetWindowMode();\n"
            "            if (mode == WindowMode::WINDOW_MODE_FULLSCREEN) {\n"
            "                LOGI(\"recover button clicked\");\n"
            "                windowManager->WindowRecover();\n"
            "            } else {\n"
            "                LOGI(\"maximize button clicked\");\n"
            "                windowManager->WindowMaximize();\n"
            "            }\n"
            "        }));\n"
            "    controlButtonsRow->AddChild(BuildControlButton(InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_MINIMIZE,\n"
            "        [wk = WeakClaim(RawPtr(windowManager))](GestureEvent& info) {\n"
            "            auto windowManager = wk.Upgrade();\n"
            "            CHECK_NULL_VOID(windowManager);\n"
            "            LOGI(\"minimize button clicked\");\n"
            "            windowManager->WindowMinimize();\n"
            "        }));\n"
            "    controlButtonsRow->AddChild(BuildControlButton(\n"
            "        InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_CLOSE,\n"
            "        [wk = WeakClaim(RawPtr(windowManager))](GestureEvent& info) {\n"
            "            auto windowManager = wk.Upgrade();\n"
            "            CHECK_NULL_VOID(windowManager);\n"
            "            LOGI(\"close button clicked\");\n"
            "            windowManager->WindowClose();\n"
            "        },\n"
            "        true));\n"
        )
        new_add = (
            "    // add leftSplit / close / maximize / minimize button\n"
            "    auto splitBtn = BuildControlButton(InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_SPLIT_LEFT,\n"
            "        [wk = WeakClaim(RawPtr(windowManager))](GestureEvent& info) {\n"
            "            auto windowManager = wk.Upgrade();\n"
            "            CHECK_NULL_VOID(windowManager);\n"
            "            LOGI(\"left split button clicked\");\n"
            "            windowManager->FireWindowSplitCallBack();\n"
            "        });\n"
            "    auto maximizeBtn = BuildControlButton(InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_MAXIMIZE,\n"
            "        [wk = WeakClaim(RawPtr(windowManager))](GestureEvent& info) {\n"
            "            auto windowManager = wk.Upgrade();\n"
            "            CHECK_NULL_VOID(windowManager);\n"
            "            auto mode = windowManager->GetWindowMode();\n"
            "            if (mode == WindowMode::WINDOW_MODE_FULLSCREEN) {\n"
            "                LOGI(\"recover button clicked\");\n"
            "                windowManager->WindowRecover();\n"
            "            } else {\n"
            "                LOGI(\"maximize button clicked\");\n"
            "                windowManager->WindowMaximize();\n"
            "            }\n"
            "        });\n"
            "    auto minimizeBtn = BuildControlButton(InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_MINIMIZE,\n"
            "        [wk = WeakClaim(RawPtr(windowManager))](GestureEvent& info) {\n"
            "            auto windowManager = wk.Upgrade();\n"
            "            CHECK_NULL_VOID(windowManager);\n"
            "            LOGI(\"minimize button clicked\");\n"
            "            windowManager->WindowMinimize();\n"
            "        });\n"
            "    auto closeBtn = BuildControlButton(\n"
            "        InternalResource::ResourceId::CONTAINER_MODAL_WINDOW_CLOSE,\n"
            "        [wk = WeakClaim(RawPtr(windowManager))](GestureEvent& info) {\n"
            "            auto windowManager = wk.Upgrade();\n"
            "            CHECK_NULL_VOID(windowManager);\n"
            "            LOGI(\"close button clicked\");\n"
            "            windowManager->WindowClose();\n"
            "        },\n"
            "        true);\n"
            "    if (SystemProperties::IsMacWindowButtons()) {\n"
            "        controlButtonsRow->AddChild(splitBtn);\n"
            "        controlButtonsRow->AddChild(closeBtn);\n"
            "        controlButtonsRow->AddChild(minimizeBtn);\n"
            "        controlButtonsRow->AddChild(maximizeBtn);\n"
            "    } else {\n"
            "        controlButtonsRow->AddChild(splitBtn);\n"
            "        controlButtonsRow->AddChild(maximizeBtn);\n"
            "        controlButtonsRow->AddChild(minimizeBtn);\n"
            "        controlButtonsRow->AddChild(closeBtn);\n"
            "    }\n"
        )
        replace_once(view, old_add, new_add)

    # ---- 6. enhance view ----
    ev = os.path.join(cm, "enhance/container_modal_view_enhance.cpp")
    text = read(ev)
    if MARK not in text.split("RefPtr<FrameNode> ContainerModalViewEnhance::AddControlButtons")[-1][:4000]:
        # make sure the property check is actually used inside AddControlButtons
        pass
    if "if (SystemProperties::IsMacWindowButtons()) {\n        containerTitleRow->AddChild(closeBtn);" not in text:
        replace_once(ev,
                     "    BondingMaxBtnInputEvent(maximizeBtn, containerNode);\n"
                     "    containerTitleRow->AddChild(maximizeBtn);\n",
                     "    BondingMaxBtnInputEvent(maximizeBtn, containerNode);\n")
        replace_once(ev,
                     "    minimizeBtn->UpdateInspectorId(\"EnhanceMinimizeBtn\");\n"
                     "    containerTitleRow->AddChild(minimizeBtn);\n",
                     "    minimizeBtn->UpdateInspectorId(\"EnhanceMinimizeBtn\");\n")
        replace_once(ev,
                     "    closeBtn->UpdateInspectorId(\"EnhanceCloseBtn\");\n"
                     "    containerTitleRow->AddChild(closeBtn);\n",
                     "    closeBtn->UpdateInspectorId(\"EnhanceCloseBtn\");\n"
                     "    if (SystemProperties::IsMacWindowButtons()) {\n"
                     "        containerTitleRow->AddChild(closeBtn);\n"
                     "        containerTitleRow->AddChild(minimizeBtn);\n"
                     "        containerTitleRow->AddChild(maximizeBtn);\n"
                     "    } else {\n"
                     "        containerTitleRow->AddChild(maximizeBtn);\n"
                     "        containerTitleRow->AddChild(minimizeBtn);\n"
                     "        containerTitleRow->AddChild(closeBtn);\n"
                     "    }\n")

    # ---- 7. classic pattern ----
    pattern = os.path.join(cm, "container_modal_pattern.cpp")
    if "system_properties.h" not in read(pattern):
        replace_once(pattern,
                     "#include \"base/utils/utils.h\"\n",
                     "#include \"base/utils/utils.h\"\n#include \"base/utils/system_properties.h\"\n")
    if "ContainerModalPattern::GetTitleItemByIndex(" not in read(pattern):
        replace_once(pattern,
                     "void ContainerModalPattern::InitLayoutProperty()\n",
                     "RefPtr<UINode> ContainerModalPattern::GetTitleItemByIndex(\n"
                     "    const RefPtr<FrameNode>& controlButtonsNode, int32_t originIndex)\n"
                     "{\n"
                     "    if (SystemProperties::IsMacWindowButtons() && controlButtonsNode->GetChildren().size() == 4) {\n"
                     "        constexpr int32_t macIndexMap[4] = { 0, 3, 2, 1 };\n"
                     "        if (originIndex >= 0 && originIndex < 4) {\n"
                     "            return controlButtonsNode->GetChildAtIndex(macIndexMap[originIndex]);\n"
                     "        }\n"
                     "    }\n"
                     "    return controlButtonsNode->GetChildAtIndex(originIndex);\n"
                     "}\n"
                     "\n"
                     "void ContainerModalPattern::InitLayoutProperty()\n")
    text = read(pattern)
    if "HideMacSplit" not in text:
        replace_once(pattern,
                     "    buttonsRowProperty->UpdateMainAxisAlign(FlexAlign::FLEX_END);\n"
                     "    buttonsRowProperty->UpdateCrossAxisAlign(FlexAlign::CENTER);\n",
                     "    if (SystemProperties::IsMacWindowButtons()) {\n"
                     "        buttonsRowProperty->UpdateMainAxisAlign(FlexAlign::FLEX_START);\n"
                     "        PaddingProperty buttonsRowPadding;\n"
                     "        buttonsRowPadding.left = CalcLength(MAC_TITLE_PADDING_START);\n"
                     "        buttonsRowProperty->UpdatePadding(buttonsRowPadding);\n"
                     "    } else {\n"
                     "        buttonsRowProperty->UpdateMainAxisAlign(FlexAlign::FLEX_END);\n"
                     "    }\n"
                     "    buttonsRowProperty->UpdateCrossAxisAlign(FlexAlign::CENTER);\n")
        replace_once(pattern,
                     "    PaddingProperty padding { std::nullopt, GetControlButtonRowWidth(), std::nullopt, std::nullopt };\n"
                     "    titleRowProperty->UpdatePadding(padding);\n",
                     "    PaddingProperty padding;\n"
                     "    if (SystemProperties::IsMacWindowButtons()) {\n"
                     "        padding.left = GetControlButtonRowWidth();\n"
                     "    } else {\n"
                     "        padding.right = GetControlButtonRowWidth();\n"
                     "    }\n"
                     "    titleRowProperty->UpdatePadding(padding);\n")
        replace_once(pattern,
                     "    auto row = GetControlButtonRow();\n"
                     "    int32_t buttonNum = row->GetChildren().size();\n"
                     "\n"
                     "    return CalcLength(TITLE_ELEMENT_MARGIN_HORIZONTAL * (buttonNum - 1) + TITLE_BUTTON_SIZE * buttonNum +\n"
                     "                      TITLE_PADDING_START + TITLE_PADDING_END);\n",
                     "    auto row = GetControlButtonRow();\n"
                     "    int32_t buttonNum = row->GetChildren().size();\n"
                     "    bool macButtons = SystemProperties::IsMacWindowButtons();\n"
                     "    Dimension buttonSize = macButtons ? MAC_TITLE_BUTTON_SIZE : TITLE_BUTTON_SIZE;\n"
                     "    Dimension margin = macButtons ? MAC_TITLE_ELEMENT_MARGIN_HORIZONTAL : TITLE_ELEMENT_MARGIN_HORIZONTAL;\n"
                     "    Dimension paddingStart = macButtons ? MAC_TITLE_PADDING_START : TITLE_PADDING_START;\n"
                     "    Dimension paddingEnd = macButtons ? ZERO_PADDING : TITLE_PADDING_END;\n"
                     "\n"
                     "    return CalcLength(margin * (buttonNum - 1) + buttonSize * buttonNum + paddingStart + paddingEnd);\n")
        replace_once(pattern,
                     "    auto leftSplitButton =\n"
                     "        AceType::DynamicCast<FrameNode>(controlButtonsNode->GetChildAtIndex(LEFT_SPLIT_BUTTON_INDEX));\n"
                     "    CHECK_NULL_VOID(leftSplitButton);\n"
                     "    leftSplitButton->GetLayoutProperty()->UpdateVisibility(hideSplit ? VisibleType::GONE : VisibleType::VISIBLE);\n",
                     "    auto leftSplitButton =\n"
                     "        AceType::DynamicCast<FrameNode>(GetTitleItemByIndex(controlButtonsNode, LEFT_SPLIT_BUTTON_INDEX));\n"
                     "    CHECK_NULL_VOID(leftSplitButton);\n"
                     "    bool hideMacSplit = SystemProperties::IsMacWindowButtons();\n"
                     "    leftSplitButton->GetLayoutProperty()->UpdateVisibility(\n"
                     "        (hideSplit || hideMacSplit) ? VisibleType::GONE : VisibleType::VISIBLE);\n")
        replace_once(pattern,
                     "    auto maximizeButton =\n"
                     "        AceType::DynamicCast<FrameNode>(controlButtonsNode->GetChildAtIndex(MAX_RECOVER_BUTTON_INDEX));\n",
                     "    auto maximizeButton =\n"
                     "        AceType::DynamicCast<FrameNode>(GetTitleItemByIndex(controlButtonsNode, MAX_RECOVER_BUTTON_INDEX));\n")
        replace_once(pattern,
                     "    auto minimizeButton = AceType::DynamicCast<FrameNode>(controlButtonsNode->GetChildAtIndex(MINIMIZE_BUTTON_INDEX));\n",
                     "    auto minimizeButton = AceType::DynamicCast<FrameNode>(\n"
                     "        GetTitleItemByIndex(controlButtonsNode, MINIMIZE_BUTTON_INDEX));\n")
        replace_once(pattern,
                     "    auto widthByPx = (TITLE_PADDING_START + TITLE_PADDING_END).ConvertToPx() + buttons.Width();\n"
                     "    buttons.SetLeft(containerModal.Width() - widthByPx);\n",
                     "    float widthByPx = 0.0f;\n"
                     "    if (SystemProperties::IsMacWindowButtons()) {\n"
                     "        widthByPx = MAC_TITLE_PADDING_START.ConvertToPx() + buttons.Width();\n"
                     "        buttons.SetLeft(0);\n"
                     "    } else {\n"
                     "        widthByPx = (TITLE_PADDING_START + TITLE_PADDING_END).ConvertToPx() + buttons.Width();\n"
                     "        buttons.SetLeft(containerModal.Width() - widthByPx);\n"
                     "    }\n")
        replace_once(pattern,
                     "void ContainerModalPattern::ChangeControlButtons(bool isFocus)\n"
                     "{\n"
                     "    auto containerNode = GetHost();\n",
                     "void ContainerModalPattern::ChangeControlButtons(bool isFocus)\n"
                     "{\n"
                     "    if (SystemProperties::IsMacWindowButtons()) {\n"
                     "        return;\n"
                     "    }\n"
                     "    auto containerNode = GetHost();\n")

    # ---- 8. enhance pattern ----
    ep = os.path.join(cm, "enhance/container_modal_pattern_enhance.cpp")
    text = read(ep)
    if "macIndexReverse" not in text:
        replace_once(ep,
                     "RefPtr<UINode> ContainerModalPatternEnhance::GetTitleItemByIndex(\n"
                     "    const RefPtr<FrameNode>& controlButtonsNode, int32_t originIndex)\n"
                     "{\n"
                     "    return controlButtonsNode->GetChildAtIndex(originIndex);\n"
                     "}\n",
                     "RefPtr<UINode> ContainerModalPatternEnhance::GetTitleItemByIndex(\n"
                     "    const RefPtr<FrameNode>& controlButtonsNode, int32_t originIndex)\n"
                     "{\n"
                     "    if (SystemProperties::IsMacWindowButtons()) {\n"
                     "        auto macIndexReverse = static_cast<int32_t>(controlButtonsNode->GetChildren().size()) - 1 -\n"
                     "            originIndex;\n"
                     "        return controlButtonsNode->GetChildAtIndex(macIndexReverse);\n"
                     "    }\n"
                     "    return controlButtonsNode->GetChildAtIndex(originIndex);\n"
                     "}\n")
        replace_once(ep,
                     "void ContainerModalPatternEnhance::ChangeControlButtons(bool isFocus)\n"
                     "{\n"
                     "    auto controlButtonsNode = GetControlButtonRow();\n",
                     "void ContainerModalPatternEnhance::ChangeControlButtons(bool isFocus)\n"
                     "{\n"
                     "    if (SystemProperties::IsMacWindowButtons()) {\n"
                     "        return;\n"
                     "    }\n"
                     "    auto controlButtonsNode = GetControlButtonRow();\n")

    print(f"patched {root}")


def main():
    if len(sys.argv) < 2:
        print("usage: patch-mac-window-buttons.py <tree-root> [<tree-root>...]")
        return 1
    for root in sys.argv[1:]:
        patch_tree(root)
    return 0


if __name__ == "__main__":
    sys.exit(main())