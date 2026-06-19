# Mac Computer Use (MCU)

Atomic macOS desktop automation tools for AI-driven computer use. Built in Swift, inspired by [Anthropic's Computer Use](https://docs.anthropic.com/en/docs/build-with-claude/computer-use) and the reverse-engineered [Codex Computer Use](https://github.com/paralym/codex-computer-use-cli).

## Philosophy

**Only atomic primitives. No hardcoded workflows.**

MCU provides 6 atomic tools. An AI agent (like Claude, GPT-4V, or any multimodal LLM) looks at screenshots and AX trees, decides what to do, and calls these primitives one step at a time — exactly like a human sitting at the computer.

```
┌─────────┐     screenshot      ┌──────────┐     click/type/key     ┌─────────┐
│  macOS  │ ──────────────────► │  AI LLM  │ ──────────────────────► │  macOS  │
│ Desktop │ ◄────────────────── │ (vision) │ ◄────────────────────── │ Desktop │
└─────────┘    AX Tree + image  └──────────┘     tool result         └─────────┘
```

## Architecture

### 4-Tier Click Strategy

| Tier | Method | Moves mouse? | Best for |
|------|--------|:---:|----------|
| **1** | `AXUIElementPerformAction(el, "AXPress")` | ❌ | Native AppKit buttons |
| **2** | AX hit-test → AXPress (walk ancestor chain) | ❌ | Unknown element at position |
| **3** | `CGEvent.postToPid` | ❌ | Targeted process clicks |
| **4** | Global HID `CGEvent.post` | ✅ | Web apps, file dialogs |

Use `--hid` flag to force Tier 4 (required for Chrome file upload dialogs and other web app interactions that need real user gestures).

### CGEvent Unicode Typing (No IME Issues)

Text input uses `CGEventKeyboardSetUnicodeString` — it sends raw Unicode characters directly to the system, **completely bypassing the Input Method Editor (IME)**. This means:

- ✅ Chinese, Japanese, Korean text works perfectly
- ✅ No candidate word popups
- ✅ No garbage characters from IME interception

### Skyshot = Screenshot + AX Tree

The `screenshot` command captures both a PNG image (via ScreenCaptureKit) and the full Accessibility tree. The AI sees the image and the structured element list together:

```
$ mcu screenshot Finder

App: Finder
Window: Documents
Elements (120):

0 菜单栏
    1 菜单栏项 Apple
    2 菜单栏项 访达
...
9 标准窗口 Documents
    10 分离组
        11 滚动区
            12 外框 边栏
                13 外框行
                    14 单元格
                        15 文本 Value: 最近使用
...

Screenshot saved: /tmp/mcu-Finder.png
```

## Installation

```bash
git clone https://github.com/HarmmerRay/mac-computer-use.git
cd mac-computer-use
swift build -c release
```

### Permissions

MCU requires two macOS permissions:

1. **Accessibility** — for AX API and CGEvent input
2. **Screen Recording** — for ScreenCaptureKit screenshots

```bash
# Check status
.build/release/mcu permissions

# Request interactively
.build/release/mcu permissions --request
```

Then grant access in **System Settings → Privacy & Security**.

> ⚠️ The binary path shown by `mcu permissions` is the one that needs to be authorized. If you rebuild, you may need to re-grant.

## Usage

### CLI Commands

```bash
mcu permissions [--request]          # Check/request permissions
mcu list-apps                        # List running applications
mcu activate <app>                   # Bring app to foreground
mcu screenshot <app> [--output PATH] # Capture Skyshot (screenshot + AX tree)
mcu screenshot screen                # Full screen screenshot
mcu click <app> <target> [--hid]     # Click element by index or x,y
mcu type <app> <text>                # Type text (CGEvent Unicode)
mcu key <app> <keyspec>              # Press key combo (super+c, Return, etc.)
mcu scroll <app> <x,y> <dir>         # Scroll at position
mcu drag <app> <x,y> <x,y>           # Drag between points
```

### App Name Matching

App names are matched against `localizedName`, `bundleIdentifier`, and executable name. Examples:

```bash
mcu activate Chrome      # Matches "Google Chrome" via bundle ID
mcu activate Finder      # Matches "访达" via bundle ID
mcu activate "Google Chrome"  # Exact name match
```

### Key Syntax (xdotool-style)

```bash
mcu key Chrome "super+c"           # Cmd+C
mcu key Chrome "ctrl+shift+a"      # Ctrl+Shift+A
mcu key Chrome "super+shift+g"     # Cmd+Shift+G (Go to Folder)
mcu key Chrome "Return"            # Enter key
mcu key Chrome "escape"            # Esc key
mcu key Chrome "super+t"           # New tab
```

## End-to-End Example: File Upload

Here's a complete AI-driven file upload flow using only atomic tools:

```bash
mcu activate Chrome
mcu click Chrome "756,460" --hid        # Click upload button (needs real gesture)
mcu key Chrome "super+shift+g"          # Open "Go to Folder" in file dialog
mcu type Chrome "/Users/zy/Desktop"     # Type path (no IME issues!)
mcu key Chrome "return"                 # Navigate to directory
mcu click Chrome 253 --hid              # Select file in dialog
mcu screenshot Chrome                   # Verify state via AX tree
mcu click Chrome 293                    # Click "Open" via AXPress (no mouse move!)
```

## Technical Stack

| Component | Technology |
|-----------|-----------|
| Language | Swift 5.9+ |
| Platform | macOS 14+ (Sonoma) |
| Screenshots | ScreenCaptureKit |
| Accessibility | ApplicationServices (AXUIElement) |
| Input | CoreGraphics (CGEvent) |
| CLI | swift-argument-parser |
| Architecture | Atomic primitives + 4-tier click degradation |

## Project Structure

```
mac-computer-use/
├── Package.swift
├── Sources/
│   ├── MCU/                  # CLI entry point
│   │   └── main.swift
│   └── MCUCore/              # Core library
│       ├── AXHelper.swift         # AXUIElement extensions
│       ├── AXTreeNode.swift       # Tree node model
│       ├── AXTreeWalker.swift     # Tree traversal + filtering
│       ├── Skyshot.swift          # Screenshot + AX tree + element cache
│       ├── ScreenCapture.swift    # ScreenCaptureKit wrapper
│       ├── MouseController.swift  # CGEvent mouse (click, scroll, drag)
│       ├── KeyboardController.swift # CGEvent keyboard (type, key)
│       ├── KeySyntaxParser.swift  # xdotool-style key parser
│       └── Permissions.swift      # Accessibility + Screen Recording
└── tests/
    └── upload-test-page.html  # Test page for file upload
```

## License

MIT
