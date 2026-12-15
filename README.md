# Godot UI Studio

[日本語](README.ja.md)

Godot UI Studio is a Godot 4.8 editor add-on for building interfaces in a declarative text format (`.gdui`). Select a control in the live preview and edit its properties to update the source. Godot imports each file as a standard `PackedScene` that you can instance in your game.

## Try the counter

1. Open [project.godot](project.godot) in Godot 4.8.
2. Select **UI Studio** at the top of the editor. The counter example opens.
3. Click the **UI Studio** heading in the preview. The editor selects the label in the hierarchy and moves the caret to its source line.
4. In **プロパティ** (Properties), change `font_size` from `32` to `48` and press Enter. The number changes in the source and the heading grows in the preview.
5. Click **保存** (Save).
6. Press F5 to run the project. Click **Count up**. The button changes to **Count again**, and the counter increases by one with each click.

To use the add-on in another project, copy `addons/godot_ui_studio` into that project's `addons` folder. Enable **Godot UI Studio** under **Project Settings > Plugins**. In **UI Studio**, click **新規** (New) to create a source file.

## Write a UI

Indent child controls beneath their parent. End a declaration with a colon when it has a block of child controls or properties.

```text
CenterContainer:
    script: "res://examples/main_menu.gd"
    VStack(spacing: 12):
        Text("UI Studio").font_size(32)
        Text("0").name("Count").horizontal_alignment(center)
        Button("Count up").script("res://examples/count_button.gd").pressed(count_up)
```

Use built-in Godot control names or aliases. For example, `VStack`, `HStack`, and `Text` create a `VBoxContainer`, an `HBoxContainer`, and a `Label`, respectively. Other aliases include `Grid`, `Image`, `ScrollView`, and `Spacer`. Both declarations below create the same label.

```text
Text("Start").font_size(24)
```

```text
Label:
    text: "Start"
    font_size: 24
```

| Value | Example |
| --- | --- |
| String or boolean | `text: "Start"`, `visible: true` |
| Number or enum value | `font_size: 24`, `horizontal_alignment: center` |
| Size | `custom_minimum_size: Vector2(240, 48)` |
| Color | `font_color: "#91d5ff"` |
| Project resource | `theme: "res://ui/menu_theme.tres"` |
| Signal handler | `pressed: count_up` or `.onPressed(count_up)` |

Property names and value types follow the target control. Enclose strings in double quotes. Use `#` for a comment that extends to the end of the line.

### Attach scripts

Use `script: "res://…"` or `.script("res://…")` on any control. The script must extend the control's class or one of its base classes. You can leave the root unscripted. UI Studio checks each script path and base class but leaves scripts off the preview controls.

In the counter example, [the button script](examples/count_button.gd) changes its own text in `_pressed()`. Signal bindings in the source still target the root. For example, `.pressed(count_up)` calls `count_up()` in [the root script](examples/main_menu.gd). Give each handler the arguments its Godot signal emits.

## Edit in UI Studio

| Action | Result |
| --- | --- |
| Click a source line, a hierarchy item, or a control in the preview | Select the same element in all three views and show its properties. |
| Edit a property value and press Enter | Replace that value in the source while preserving surrounding comments, whitespace, and line endings. |
| Click **子を追加** (Add child) or **削除** (Delete) | Add a child to the selection or delete the selected subtree. |
| Drag an item above or below a sibling in the hierarchy | Move the item and its children together. |
| Press Ctrl+Z in the source editor | Undo a text edit, property change, or hierarchy edit. |
| Choose a resolution above the preview | Inspect the layout in a landscape or portrait viewport. |
| Right-click a `.gdui` file in the FileSystem dock and select **UI Studio で開く** (Open in UI Studio) | Open the source for editing. |
| Click **シーンを書き出す** (Export scene) | Save a separate `.tscn` scene from the current source. |

If the source contains an error, the editor shows its location and cause below the panes and keeps the last valid preview. With UI Studio visible, it reloads changes you save in an external editor. If both editors have changes, use **別名保存** (Save as) to keep your local edits.

The exported scene includes signal connections and references to external resources. When moving it to another project, copy the scripts and themes it references. Keep the `.gdui` file for further edits in UI Studio.

## Convert an existing UI scene

1. In **UI Studio**, click **開く** (Open) and choose a `.tscn` file in your project. Try the [example panel](examples/panel.tscn).
2. Confirm the destination `.gdui` filename and click **Save**. UI Studio opens the generated source.

You can also right-click a `.tscn` file in the FileSystem dock and select **.gdui に変換** (Convert to .gdui). The converter handles scenes made of built-in Godot controls. It preserves node names and hierarchy, anchors and offsets, supported properties, external scripts and other resource references at any depth, and ordinary signal connections to the root.

Conversion stops and displays a reason if the scene uses an unsupported feature. Examples include inherited scenes, child scene instances, groups, embedded resources, connections to child nodes, and bound signal arguments. To convert a scene with a built-in theme or `StyleBox`, save that resource as an external `.tres` file in Godot first.

## Design and references

UI Studio uses native Godot controls in a dedicated editor. The parser records the parent of each element and the line and column range of each property value. A property edit replaces just that range. The preview, importer, and scene exporter use the same compiler.

| Project | Design reference |
| --- | --- |
| Estragon (MIT) | Estragon maps generated code ranges back to the source. UI Studio uses source ranges to edit values and synchronize the selection. [Source map implementation](https://github.com/papercraftgames/Estragon/blob/4640962f04544354934d7b27c43931d7da986904/addons/estragon/compiler/source_map.gd) |
| SwiftGodotBuilder (MIT) | Its Swift result builder collects elements and applies them to Godot nodes. UI Studio separates parsing from node creation and uses native controls for layout. [Rich text builder](https://github.com/johnsusek/SwiftGodotBuilder/blob/b882575c0eed60f973097487a78d137c32c82914/Sources/SwiftGodotBuilder/Components/UI/RichTextLabel.swift) |
| GodArkup | The Asset Library entry describes its preview and scene generation features. [Godot Asset Library](https://godotengine.org/asset-library/asset/4143) |

The development workspace keeps the two MIT reference checkouts in the Git-ignored `.references` directory. The add-on is an independent GDScript implementation. The `.gdui` language supports static control declarations and signal connections. Use a Godot script for state updates. Conditional declarations and list generation are potential future additions.

## Run the tests

From the project root, run the test suite with Python 3 and Godot 4.8. Pass the path to your Godot executable. For example, on Windows you can run the following PowerShell command.

```powershell
python tests/run.py "$env:USERPROFILE\.local\godot\4.8-stable\Godot_v4.8-stable_win64_console.exe"
```

The tests open a temporary project to check editing, saving, undo, and conflicts with external changes. They also exercise the counter in imported and exported scenes and launch the demo.
