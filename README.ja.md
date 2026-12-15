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

どの階層のControlにも`script: "res://…"`または`.script("res://…")`でスクリプトを指定できます。対象のクラスか、その基底クラスを継承したスクリプトを使います。ルートのスクリプトは省略できます。UI Studioはパスと継承元を検証し、プレビューではどのノードにもスクリプトをアタッチしません。

カウンターの例では、[ボタンのスクリプト](examples/count_button.gd)が`_pressed()`で自身の表示を変更します。`.gdui`に記述したシグナルの接続先は引き続きルートです。例えば、`.pressed(count_up)`は[ルートのスクリプト](examples/main_menu.gd)の`count_up()`を呼び出します。ハンドラーの引数はシグナルの引数に合わせます。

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

ファイルシステムドックで`.tscn`を右クリックし、［.gdui に変換］を選ぶこともできます。組み込みControlで構成したシーンが対象です。ノード名と階層、アンカーと余白、対応するプロパティ、各階層の外部スクリプトやリソースへの参照、ルートへの通常のシグナル接続を引き継ぎます。

継承シーン、子シーンのインスタンス、グループ、組み込みリソース、子ノードを接続先とするシグナル、引数をバインドした接続などがある場合、変換は停止し、画面下部に理由が表示されます。組み込みテーマやStyleBoxは、Godotで外部の`.tres`として保存すると参照できます。

## 設計と参考実装

「Godot宣言的UI設計」で検討した案から、Godot標準Controlと専用エディタによる双方向編集を採用しました。パーサーは、各要素の親子関係と各値のソース上の行・開始列・終了列を記録します。プロパティ編集はこの範囲を置換します。プレビュー、インポート、シーン書き出しには同じコンパイラーを使います。

| 調査対象 | 確認した実装と設計への反映 |
| --- | --- |
| Estragon（MIT） | コンパイラーが生成コードの範囲と元ソースの位置を対応付けています。UI Studioでは、各値の元ソース範囲をInspector編集と選択同期に使います。[調査したソース](https://github.com/papercraftgames/Estragon/blob/4640962f04544354934d7b27c43931d7da986904/addons/estragon/compiler/source_map.gd) |
| SwiftGodotBuilder（MIT） | Swiftの結果ビルダーで要素を集め、Godotのノードへ適用しています。UI Studioも宣言の解析とノード生成を分け、標準Controlにレイアウトを委ねます。[調査したソース](https://github.com/johnsusek/SwiftGodotBuilder/blob/b882575c0eed60f973097487a78d137c32c82914/Sources/SwiftGodotBuilder/Components/UI/RichTextLabel.swift) |
| GodArkup | 公開リポジトリを取得できなかったため、Asset Libraryに記載されたプレビューとシーン生成の仕様を確認しました。[Godot Asset Library](https://godotengine.org/asset-library/asset/4143) |

クローンしたMITの2件は`.references`にあります。アドオン本体はGDScriptで独自に実装しました。組み込みControlの静的な宣言とシグナル接続を扱います。状態の更新は通常のGodotスクリプトに記述します。DSL内の条件分岐とリスト生成は今後の実装候補です。

## テストを実行する

Python 3とGodot 4.8を使います。プロジェクトのルートで次のコマンドを実行します。引数にはGodotの実行ファイルのパスを指定します。

```powershell
python tests/run.py "$env:USERPROFILE\.local\godot\4.8-stable\Godot_v4.8-stable_win64_console.exe"
```

テストは一時プロジェクトでエディタを起動し、編集・保存・取り消し・競合処理を確認します。その後、インポートしたシーンと書き出したシーンの両方でカウンターを操作し、デモの起動を確認します。
