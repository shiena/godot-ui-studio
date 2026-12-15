# Godot UI Studio

[日本語](README.ja.md)

Godot UI Studio is a Godot 4.8 editor add-on for building interfaces in a declarative text format (`.gdui`). Select a control in the live preview and edit its properties to update the source. Godot imports each file as a standard `PackedScene` that you can instance in your game.

[![Godot UI Studio showing the photo mode example in the live preview](https://i.ytimg.com/vi/cgibcMWW18A/maxresdefault.jpg)](https://youtu.be/cgibcMWW18A)

[▶ Watch the 49-second demo on YouTube](https://youtu.be/cgibcMWW18A)

## Try the live preview

1. Open [project.godot](project.godot) in Godot 4.8 and select **UI Studio**. The [Overlook photo mode demo](examples/photo_mode.gdui) opens at 1280 × 720.
2. In `@state`, change `sun_height` from `52` to `8` and `panel_width` from `416` to `576`. Watch the sun set and the settings panel expand. Edit `title` to rename the heading.
3. Add `Text("Alpine Lake")` as a sibling just below the title in the settings stack. Add `Button("Save shot")` below the label, then delete both lines one at a time. The preview updates as you type.
4. Choose **Interact** to try the sliders, birds, grid and cinema bars. **Stop** restores the state from the source. Press F5 to run the demo.

Use **Code**, **Split** and **Preview** on the toolbar to switch views without losing the caret or undo history. The [counter example](examples/main_menu.gdui) is still available under **Open**.

To use the add-on in another project, copy `addons/godot_ui_studio` into that project's `addons` folder. Enable **Godot UI Studio** under **Project Settings > Plugins**. In **UI Studio**, click **New** to create a source file.

UI Studio follows the Godot editor language. It uses Japanese when the editor is set to Japanese and English otherwise. The **Language** menu above the preview changes only the preview.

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

The [button script](examples/count_button.gd) changes its own text in `_pressed()`. The shorthand `.pressed(count_up)` calls `count_up()` on the [root](examples/main_menu.gd). You can also declare a registered GDScript class directly, for example `HealthBar` if your project defines `class_name HealthBar` on a Control. Set exported properties and connect custom signals by name.

### Embed GDScript

Define a named `@script` at the top level, before or after the UI. Use the unquoted name in `.script(CountButton)` or `script: CountButton`. Each name must be a unique identifier in the file. The two buttons below share one script and keep separate counters.

```text
VStack:
    Button("Count").script(CountButton)
    HStack:
        Button("Add").script(CountButton)

@script("CountButton"):
    extends Button

    @export var count := 0

    func _pressed() -> void:
        count += 1
        text = str(count)
```

To create a script, select a node and click **Embed Script**. Click the script icon in the hierarchy to edit the body without the outer indentation and use Godot’s GDScript completion. Save the script to update its block. If the UI has other unsaved edits, save the `.gdui` file as well.

- For an undefined name in `.script(CountButton)`, press **Ctrl+.** or click the light bulb to create a local `@script` or a new `.gd` file. **F12**, **Ctrl+click**, and the right-click menu offer the same actions. UI Studio infers the nearest common base class from all nodes that use that name. In an empty `.script()`, select **Create New @script** to generate a name and definition.
- A yellow warning marks an unused definition. Its GDScript body can remain unfinished while the rest of the UI previews and exports. The export message lists omitted scripts. Press **Ctrl+.** on the definition to remove it, or leave it in the source. **Ctrl+Z** undoes each change to the source. Files created on disk remain in place.
- Place the caret on a script reference to highlight its definition. Place it on the name in the definition to highlight every reference. **F12** or **Ctrl+click** jumps to the definition or opens an external script. **Alt+Left** returns from an in-file jump.
- Right-click the definition or a reference and choose **Script → Save as External Script…** to extract a new `.gd` file and update all references. Undo restores the source and leaves the new file on disk.
- UI Studio edits a working copy under `.godot/ui_studio/`. If both editors change the same block, UI Studio keeps both versions and reports the working path. Review that copy before clearing the cache. Use `res://` paths for dependencies. Scene-specific node completion can differ because the working copy is separate from the scene.

Exporting the [example with two scripts](examples/embedded.gdui) creates one built-in GDScript resource per referenced definition. Converting the scene back preserves shared references. Unreferenced definitions stay in the original `.gdui`.

### Connect signals

Use a JSON object to target a node by its path from the scene root. Use an array for multiple handlers. This button changes one label and hides the other once.

```text
VStack:
    Text("Ready").name("Status")
    Text("Details").name("Details")
    Button("Finish"):
        pressed: [{"target":"Status","method":"set_text","bind":["Done"]},{"target":"Details","method":"hide","flags":4}]
```

`target` defaults to `.`. The integer `unbind` drops trailing signal arguments. The array `bind` appends arguments. `flags` accepts Godot connection flags, including `4` for one-shot connections. All connections persist in the packed scene. Each signal can target a given method on a given node once.

### Reuse a scene or resource

```text
@resource("card", type: "StyleBoxFlat"):
    bg_color: "#243349"
    corner_radius_top_left: 8

PanelContainer:
    theme_override_styles/panel: resource("card")
    groups: ["menus"]
    Scene("res://examples/panel.tscn").name("Audio")
```

Use `Scene("res://…")` for a child scene and `Placeholder("res://…")` to defer loading at runtime. Both accept `.tscn` and imported `.gdui` files. Define embedded resources before referencing them. Reusing an ID shares one resource. A Control root can have nonvisual children such as `Timer`. You can apply `full_rect: true` to child controls. A parent Container still manages the layout of its children.

## Preview dynamic UI

Open [inventory.gdui](examples/inventory.gdui). Choose **Full inventory** above the preview, click **Interact**, move the HP slider and toggle **Show items**. Click **Stop** to restore the selected dataset. In edit mode, click any row to select its template in the source.

```text
@state:
    expanded: true
    items: [{"name": "Potion", "count": 3}]

VStack:
    CheckButton("Show items"):
        button_pressed: bind(expanded)
    If(expanded):
        VStack:
            ForEach(items, item):
                HStack:
                    Text(item.name)
                    Spacer()
                    Text(item.count)

@preview("Empty"):
    items: []

@preview("Full inventory"):
    items: mock("res://examples/items.json")
```

- Use snake_case names and JSON values in `@state`. Each instance gets a separate copy. A named `@preview` overrides selected values with inline data or a [project JSON file](examples/items.json). The compiler omits preview overrides from the packed scene.
- `bind(key)` reads a state field. Changes to a Range value, a toggle button, LineEdit text or an OptionButton selection also update that field. Preview interactions and game state changes never write back to the source.
- `If` expects a boolean and `ForEach` expects an array. Give each block one Control template. Wrap multiple children in a container. A row can read fields like `item.name`. Rows are reused by position. Signal paths inside a template start at its root.
- At runtime, use `$UIState.get_value("items")`, `$UIState.set_value("items", [])` or `$UIState.reset()`. The controller emits `changed(key, value)`. Scenes with state depend on [runtime/state.gd](addons/godot_ui_studio/runtime/state.gd). Keep this file at its project path when moving a dynamic scene.
- Operation mode runs built-in controls and bindings. Run the game to test your own scripts and signal handlers.

## Complete names and values

In UI Studio’s source editor, type `Button("Start").fo` and select `font_size` with the arrow keys. Press **Tab** or **Enter** to insert `font_size()` with the caret inside the parentheses. Press **Esc** to dismiss suggestions or **Ctrl+Space** to request them again.

- Start a line with a control name, an alias such as `VStack`, or a registered custom Control. After a dot or inside a block, suggestions include properties, theme overrides, signals, and the attached script’s exported variables and signals.
- Select a suggestion to see its type and available hints. For example, `.horizontal_alignment(` offers alignment values and `.disabled(` offers booleans. Resource paths and signal handlers are filtered by type and signature.
- Type `bind(` to list state keys. Inside `ForEach`, type `item.` (or your chosen row name followed by a dot) to see fields found in `@state` and inline or JSON preview data. Fields that only exist at runtime are unavailable.

## Edit in UI Studio

Each file opens in its own tab with a separate undo history. An asterisk marks unsaved edits. Click an ancestor above the source to move up the hierarchy, or use the fold arrows beside the line numbers. Click an error below the editor to reveal the relevant line.

### Source shortcuts

| Action | Result |
| --- | --- |
| F2 or Shift+F12 on a name | Rename or list references to a state key, embedded script, or explicitly named node in this document. Node references include signal target paths. The editor leaves GDScript bodies and other files unchanged. |
| Shift+Alt+F | Format indentation and spacing while preserving embedded script bodies. |
| Complete `InputRow`, `ConfirmButtons`, or `Card` | Insert an indented template at the start of a line. |
| Hover over a property or project path | See type information, available descriptions and defaults, or an image preview for textures. |
| Hold Alt and drag a number horizontally | Adjust the value and preview the layout. Undo the entire drag with Ctrl+Z. |
| Click the colored underline below a color | Open the color picker and preview the change. |

Right-click the source and choose **Edit UI** to wrap adjacent siblings, switch a vertical stack to a horizontal one or back, or remove a container with no explicit properties. The menu also lets you duplicate a subtree, convert properties between inline and block forms, and extract a bindable literal into `@state`.

To reuse a subtree, choose **Extract Subtree to .gdui…** and specify a new file. UI Studio checks that the child works independently, copies embedded scripts it uses, then replaces it with a `Scene` reference after import. Resolve dependencies on parent state or resources before extraction. Undo restores the source and keeps the new file.

To embed a saved external GDScript, right-click its path and choose **Script → Convert to Embedded Script**. Matching references share one new definition. The original file remains on disk. Scripts with `class_name` must stay external.

### Properties and preview

Use the property controls to edit booleans, numbers, vectors, colors, enums, resources, scripts and signal handlers. The reset arrow removes the explicit property. Drag one file from the FileSystem dock to the source or preview to assign a script, font, theme or texture, or add a child image or scene.

Use the mouse wheel to zoom, drag with the middle button to pan and double-click it to fit. Drag the lower-right corner to resize the viewport. In interaction mode the preview forwards wheel input to the controls.

Open **⋯** above the preview to see actual and minimum sizes and distances to the parent. Compare landscape and portrait sizes or all named `@preview` datasets in a separate window. Reopen the comparison to refresh it. You can also try a theme, select a language from project translations, edit temporary state as JSON, or save a PNG at viewport resolution. A preview rebuild resets temporary state. These options leave the document and the project's locale unchanged.

### Common actions

| Action | Result |
| --- | --- |
| Click a source line, a hierarchy item, or a control in the preview | Select the same element in all three views and show its properties. |
| Edit a property value and press Enter | Replace that value in the source while preserving surrounding comments, whitespace, and line endings. |
| Click **Add Child** or **Delete** | Add a child to the selection or delete the selected subtree. |
| Drag an item above or below a sibling in the hierarchy | Move the item and its children together. |
| Press Ctrl+Z in the source editor | Undo a text edit, property change, or hierarchy edit. |
| Choose a resolution above the preview | Inspect the layout in a landscape or portrait viewport. |
| Right-click a `.gdui` file in the FileSystem dock and select **Open in UI Studio** | Open the source for editing. |
| Click **Export Scene** | Save a separate `.tscn` scene from the current source. |

If the source contains an error, the editor shows its location and cause below the panes and keeps the last valid preview. With UI Studio visible, it reloads changes you save in an external editor. If both editors have changes, use **Save As** to keep your local edits.

The exported scene includes signal connections and references to external resources. When moving it to another project, copy the scripts and themes it references. Keep the `.gdui` file for further edits in UI Studio.

## Convert an existing UI scene

1. In **UI Studio**, click **Open** and choose a `.tscn` file in your project. Try the [example panel](examples/panel.tscn).
2. Confirm the destination `.gdui` filename and click **Save**. UI Studio opens the generated source.

You can also right-click a `.tscn` file in the FileSystem dock and select **Convert to .gdui**. Conversion reads the original scene and writes a separate source file. The root must be a Control. Supported data includes groups, scene references, placeholders, compatible exported properties, shared built-in resources and persistent signal connections. Additional property types include rectangles, numeric vectors, transforms, JSON-compatible arrays and dictionaries, and packed numeric and string arrays.

If the converter detects an unsupported feature or a changed property value, it reports the node path and reason. Inherited scenes, non-root owners, scripted or cyclic embedded resources, and some instance overrides cannot be imported. Save complex resources in external files. Keep the original `.gdui` for dynamic UI. The converter rejects generated state controllers and templates because the exported scene omits preview definitions.

## Design and references

UI Studio uses native Godot controls in a dedicated editor. The parser records the parent of each element and the line and column range of each property value. A property edit replaces just that range. The preview, importer, and scene exporter use the same compiler.

| Project | Design reference |
| --- | --- |
| Estragon (MIT) | Estragon maps generated code ranges back to the source. UI Studio uses source ranges to edit values and synchronize the selection. [Source map implementation](https://github.com/papercraftgames/Estragon/blob/4640962f04544354934d7b27c43931d7da986904/addons/estragon/compiler/source_map.gd) |
| SwiftGodotBuilder (MIT) | Its Swift result builder collects elements and applies them to Godot nodes. UI Studio separates parsing from node creation and uses native controls for layout. [Rich text builder](https://github.com/johnsusek/SwiftGodotBuilder/blob/b882575c0eed60f973097487a78d137c32c82914/Sources/SwiftGodotBuilder/Components/UI/RichTextLabel.swift) |
| GodArkup | The Asset Library entry describes its preview and scene generation features. [Godot Asset Library](https://godotengine.org/asset-library/asset/4143) |

The development workspace keeps the two MIT reference checkouts in the Git-ignored `.references` directory. The add-on is an independent GDScript implementation. Static scenes use native Godot nodes. Only sources that declare state need the state controller.

## Translate UI Studio

Use `I18n.text("Save")` with an English string literal for editor messages. Run `python tests/translations.py` to refresh the [gettext template](addons/godot_ui_studio/translations/godot_ui_studio.pot), then update [ja.po](addons/godot_ui_studio/translations/ja.po). Preserve the order and type of placeholders such as `%s` and `%d`. The add-on loads the catalog in its own translation domain, so you can leave the project's translation settings unchanged.

## Run the tests

From the project root, run the test suite with Python 3 and Godot 4.8. Pass the path to your Godot executable. For example, on Windows you can run the following PowerShell command.

```powershell
python tests/run.py "$env:USERPROFILE\.local\godot\4.8-stable\Godot_v4.8-stable_win64_console.exe"
```

The tests start separate temporary projects in English and Japanese. They check translations, formatting placeholders, editing, saving, undo, and conflicts with external changes. They also exercise the counter in imported and exported scenes and launch the demo.
