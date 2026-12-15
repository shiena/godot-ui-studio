# Godot UI Studio

[English](README.md)

Godot 4.8のエディタで、宣言的に記述したUIを編集するアドオンです。編集元はテキストファイル（`.gdui`）です。Godotがインポート時に標準の`PackedScene`を生成するため、ゲームでは通常のシーンとして使えます。

## サンプルを試す

1. Godot 4.8でこのフォルダーの`project.godot`を開きます。
2. 画面上部の［UI Studio］を選びます。カウンターのサンプルが開きます。
3. プレビューの見出し「UI Studio」をクリックします。階層内の要素とソースの該当行が選択されます。
4. ［プロパティ］の`font_size`を`32`から`48`に変更し、Enterキーを押します。ソース内の数値と見出しの大きさが変わります。
5. ［保存］をクリックします。
6. F5キーでプロジェクトを実行し、［Count up］をクリックします。ボタンの表示が［Count again］に変わり、クリックするたびに数値が1ずつ増えます。

既存のプロジェクトに導入するには、`addons/godot_ui_studio`をプロジェクトの`addons`フォルダーにコピーします。［プロジェクト設定］の［プラグイン］で［Godot UI Studio］を有効にします。［UI Studio］の［新規］からソースを作成できます。

## UIを記述する

次はサンプルの一部です。親子関係をインデントで表し、子やプロパティを持つブロックの先頭行にはコロンを付けます。

```text
CenterContainer:
    script: "res://examples/main_menu.gd"
    VStack(spacing: 12):
        Text("UI Studio").font_size(32)
        Text("0").name("Count").horizontal_alignment(center)
        Button("Count up").script("res://examples/count_button.gd").pressed(count_up)
```

`VStack`は`VBoxContainer`、`HStack`は`HBoxContainer`、`Text`は`Label`の別名です。`Grid`、`Image`、`ScrollView`、`Spacer`も使えます。Godotの組み込みControlクラス名で直接記述することもできます。例えば、次の2つの記述は同じラベルを生成します。

```text
Text("Start").font_size(24)
```

```text
Label:
    text: "Start"
    font_size: 24
```

| 指定する値 | 記述例 |
| --- | --- |
| 文字列と真偽値 | `text: "Start"`、`visible: true` |
| 数値と列挙値 | `font_size: 24`、`horizontal_alignment: center` |
| サイズ | `custom_minimum_size: Vector2(240, 48)` |
| 色 | `font_color: "#91d5ff"` |
| プロジェクト内のリソース | `theme: "res://ui/menu_theme.tres"` |
| シグナル | `pressed: count_up`、`.onPressed(count_up)` |

値の型とプロパティ名は対象のControlに従います。文字列は二重引用符で囲みます。`#`で行末までコメントを書けます。

### スクリプトをアタッチする

どの階層のControlにも`script: "res://…"`または`.script("res://…")`でスクリプトを指定できます。対象のクラスか、その基底クラスを継承したスクリプトを使います。ルートのスクリプトは省略できます。UI Studioはパスと継承元を検証し、プレビューではゲーム用スクリプトをアタッチしません。

[ボタンのスクリプト](examples/count_button.gd)は`_pressed()`で自身の表示を変更します。`.pressed(count_up)`と書くと[ルート](examples/main_menu.gd)の`count_up()`を呼びます。`class_name HealthBar`で登録したControlは`HealthBar`と直接記述できます。`@export`変数とカスタムシグナルも名前で指定できます。

### GDScriptを埋め込む

UI定義の前後に、トップレベルの`@script`を複数定義できます。ファイル内で一意の識別子を付け、`.script(CountButton)`または`script: CountButton`のように引用符なしで参照します。次の例では2つのボタンが同じスクリプトを使い、個別に回数を数えます。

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

新規作成するにはノードを選び、［スクリプトを埋め込む］を押します。階層のスクリプトアイコンをクリックすると、外側のインデントを取り除いた本文が開き、Godot標準のGDScript補完を使えます。スクリプトを保存すると元のブロックに反映されます。UIにほかの未保存の変更があるときは、`.gdui`も保存してください。

- `.script(CountButton)`のように未定義の名前を入力したら、**Ctrl+.** キーまたは電球アイコンから`@script`か外部`.gd`を作成できます。**F12**キー、**Ctrl+クリック**、右クリックメニューからも作成できます。同じ名前を参照するすべてのノードから、最も近い共通の基底クラスを推定します。空の`.script()`では、補完候補の［新規 @script を作成］で名前と定義を生成できます。
- 未使用の定義は薄い色と黄色い警告で示します。本文のGDScriptが書きかけでもプレビューや書き出しができます。書き出し時には除外した名前が表示されます。定義はソースに残り、不要なら**Ctrl+.** キーから削除できます。作成や削除によるソースの変更は**Ctrl+Z**キーで取り消せます。作成した外部ファイルは残ります。
- 参照にカーソルを置くと定義行が、定義名に置くとすべての参照行がハイライトされます。**F12**キーまたは**Ctrl+クリック**で定義に移動し、**Alt+←**キーで移動前の位置に戻れます。外部スクリプトの場合はファイルを開きます。
- 定義または参照を右クリックして［スクリプト → 外部スクリプトに保存…］を選ぶと、新しい`.gd`ファイルを作成し、すべての参照を更新します。操作を取り消すとソースが元に戻り、作成したファイルは残ります。
- 編集用のファイルは`.godot/ui_studio/`にあります。同じブロックを両方のエディタで変更すると、上書きを止めて作業ファイルのパスを表示します。キャッシュを削除する前に内容を確認してください。依存ファイルは`res://`から始まるパスで指定します。作業ファイルはシーンから独立しているため、ノードパスの補完結果が異なる場合があります。

[2つのスクリプトを使ったサンプル](examples/embedded.gdui)をシーンに書き出すと、参照されている定義ごとに組み込みのGDScriptリソースが作成されます。逆変換しても共有関係は維持されます。未参照の定義は元の`.gdui`にのみ残ります。

### シグナルを接続する

接続先はシーンルートからの相対パスで指定します。複数のハンドラーを指定するにはJSON配列を使います。次のボタンはラベルの表示を変更し、最初のクリックで別のラベルを非表示にします。

```text
VStack:
    Text("Ready").name("Status")
    Text("Details").name("Details")
    Button("Finish"):
        pressed: [{"target":"Status","method":"set_text","bind":["Done"]},{"target":"Details","method":"hide","flags":4}]
```

`target`の既定値はルートを表す`.`です。`unbind`でシグナル引数の末尾から除く個数を、`bind`で追加する引数を配列で指定します。`flags`はGodotの接続フラグです。`4`を指定すると初回だけ実行します。すべての接続をシーンに保存します。同一シグナルから同じノードの同じメソッドに接続できるのは1回です。

### シーンとリソースを再利用する

```text
@resource("card", type: "StyleBoxFlat"):
    bg_color: "#243349"
    corner_radius_top_left: 8

PanelContainer:
    theme_override_styles/panel: resource("card")
    groups: ["menus"]
    Scene("res://examples/panel.tscn").name("Audio")
```

子シーンの参照には`Scene("res://…")`、実行時に読み込みを遅らせるには`Placeholder("res://…")`を使います。どちらも`.tscn`とインポート済みの`.gdui`を指定できます。組み込みリソースは参照する前に定義します。同じIDを指定するとリソースを共有できます。ルートにはControlを使い、子には`Timer`なども置けます。子のControlにも`full_rect: true`を指定できます。親がContainerの場合、子の配置は親が管理します。

## 動的UIをプレビューする

[inventory.gdui](examples/inventory.gdui)を開き、プレビュー上部で［Full inventory］を選びます。［操作］を押し、HPスライダーと［Show items］を操作します。［停止］で選択中のデータセットの初期状態に戻ります。編集時に一覧の行をクリックすると、生成元のテンプレートをソース内で選択できます。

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

- `@state`にはスネークケースの名前とJSON形式の初期値を指定します。シーンのインスタンスごとに状態を保持します。`@preview`ではインラインデータや[プロジェクト内のJSON](examples/items.json)で値を上書きできます。書き出したシーンにプレビュー用の値は含まれません。
- `bind(key)`で状態を参照します。Rangeの値、トグルボタン、LineEditのテキスト、OptionButtonの選択は、操作すると状態にも反映されます。プレビューやゲームでの操作結果はソースに書き戻しません。
- `If`には真偽値、`ForEach`には配列を指定します。各ブロックの直下にはControlを1つ置きます。複数の要素はコンテナでまとめます。行の中では`item.name`のように値を参照できます。行は位置ごとに再利用します。テンプレート内のシグナル接続先はテンプレートのルートから指定します。
- ゲームでは`$UIState.get_value("items")`で取得し、`$UIState.set_value("items", [])`で変更、`$UIState.reset()`で初期化します。変更時に`changed(key, value)`が発生します。状態を使うシーンを移す場合は[runtime/state.gd](addons/godot_ui_studio/runtime/state.gd)も同じパスにコピーします。
- 操作モードでは組み込みControlとバインディングを試せます。ゲーム固有のスクリプトやシグナルハンドラーはゲームを実行して確認します。

## 名前や値を補完する

UI Studioのソース欄で`Button("Start").fo`と入力し、上下キーで`font_size`を選びます。**Tab**キーか**Enter**キーで確定すると、`font_size()`が挿入され、括弧の中にカーソルが移ります。**Esc**キーで候補を閉じ、**Ctrl+Space**キーで再表示できます。

- 行頭ではコントロール名、`VStack`などの別名、登録済みのカスタムControlを補完できます。ドットの後やブロック内では、プロパティ、テーマの上書き項目、シグナルに加え、アタッチしたスクリプトのエクスポート変数やシグナルも候補に含まれます。
- 候補を選ぶと、型や説明が表示されます。`.horizontal_alignment(`では配置の列挙値、`.disabled(`では真偽値を選べます。リソースのパスは型に応じて、シグナルの接続先メソッドは引数に応じて絞り込みます。
- `bind(`と入力すると状態のキーが表示されます。`ForEach`の中で`item.`のようにループ変数名の後にドットを入力すると、`@state`やプレビュー用のデータ（直接記述またはJSON）からフィールド名を補完できます。実行時にしか存在しないフィールドは候補に含まれません。

## エディタで操作する

| 操作 | 結果 |
| --- | --- |
| ソースの行、階層の要素、プレビュー上のControlをクリック | 3か所で選択を同期し、対象のプロパティを表示 |
| プロパティの値を入力してEnterキーを押す | 該当する値だけを書き換え、コメント・空白・改行を保持 |
| ［子を追加］または［削除］をクリック | 選択した要素に子を追加、または選択した部分木を削除 |
| 階層内で同じ親を持つ要素をドラッグ | 子孫をまとめて並べ替え |
| ソース欄でCtrl+Zキーを押す | コード入力、プロパティ編集、階層操作を取り消す |
| プレビュー上部の解像度を選択 | 横長または縦長のビューポートでレイアウトを確認 |
| ファイルシステムドックで`.gdui`を右クリックし、［UI Studio で開く］を選択 | 選択したファイルの編集を開始 |
| ［シーンを書き出す］をクリック | 編集中のソースから独立した`.tscn`を保存 |

ソースにエラーがあると、画面下部に位置と理由が表示されます。編集中は直前のプレビューを保持します。外部エディタで保存すると、UI Studioの表示中に変更を読み込みます。両方で編集した場合は［別名保存］で手元の編集を残せます。

`.tscn`にはシグナル接続と外部リソースへの参照が含まれます。別プロジェクトに移す場合は、参照先のスクリプトやテーマもコピーします。継続して編集する場合は`.gdui`を使います。

## 既存のUIシーンを取り込む

1. ［UI Studio］の［開く］でプロジェクト内の`.tscn`を選びます。[panel.tscn](examples/panel.tscn)で試せます。
2. 変換先の`.gdui`ファイル名を確認して［保存］をクリックします。生成したソースがUI Studioで開きます。

ファイルシステムドックで`.tscn`を右クリックし、［.gdui に変換］を選ぶこともできます。元のシーンを変更せず、別のソースファイルに変換します。ルートにはControlが必要です。グループ、子シーン参照、プレースホルダー、対応するエクスポート変数、共有する組み込みリソース、永続的なシグナル接続を引き継ぎます。プロパティには矩形、数値ベクトル、座標変換、JSONで表せる配列や辞書、数値や文字列のPacked配列も使えます。

未対応の要素やプロパティ値の変化を検出すると、対象ノードのパスと理由を示して変換を停止します。継承シーン、ルート以外の所有者、スクリプト付きまたは循環参照のある組み込みリソース、一部のインスタンス上書きには対応していません。複雑なリソースは外部ファイルに保存してください。動的UIを書き出すとプレビュー定義が除かれるため、生成した状態管理ノードやテンプレートの逆変換は停止します。編集には元の`.gdui`を使います。

## 設計と参考実装

「Godot宣言的UI設計」で検討した案から、Godot標準Controlと専用エディタによる双方向編集を採用しました。パーサーは、各要素の親子関係と各値のソース上の行・開始列・終了列を記録します。プロパティ編集はこの範囲を置換します。プレビュー、インポート、シーン書き出しには同じコンパイラーを使います。

| 調査対象 | 確認した実装と設計への反映 |
| --- | --- |
| Estragon（MIT） | コンパイラーが生成コードの範囲と元ソースの位置を対応付けています。UI Studioでは、各値の元ソース範囲をInspector編集と選択同期に使います。[調査したソース](https://github.com/papercraftgames/Estragon/blob/4640962f04544354934d7b27c43931d7da986904/addons/estragon/compiler/source_map.gd) |
| SwiftGodotBuilder（MIT） | Swiftの結果ビルダーで要素を集め、Godotのノードへ適用しています。UI Studioも宣言の解析とノード生成を分け、標準Controlにレイアウトを委ねます。[調査したソース](https://github.com/johnsusek/SwiftGodotBuilder/blob/b882575c0eed60f973097487a78d137c32c82914/Sources/SwiftGodotBuilder/Components/UI/RichTextLabel.swift) |
| GodArkup | 公開リポジトリを取得できなかったため、Asset Libraryに記載されたプレビューとシーン生成の仕様を確認しました。[Godot Asset Library](https://godotengine.org/asset-library/asset/4143) |

クローンしたMITの2件は`.references`にあります。アドオン本体はGDScriptで独自に実装しました。静的なシーンにはGodot標準のノードを使います。状態管理ノードは状態を宣言した場合のみ追加します。

## テストを実行する

Python 3とGodot 4.8を使います。プロジェクトのルートで次のコマンドを実行します。引数にはGodotの実行ファイルのパスを指定します。

```powershell
python tests/run.py "$env:USERPROFILE\.local\godot\4.8-stable\Godot_v4.8-stable_win64_console.exe"
```

テストは一時プロジェクトでエディタを起動し、編集・保存・取り消し・競合処理を確認します。その後、インポートしたシーンと書き出したシーンの両方でカウンターを操作し、デモの起動を確認します。
