# Moiwa

Emacs Lisp で実装された、手書き漢字認識エンジンです。

外部バイナリ等の依存なしで、Emacs の GUI 環境上だけで手書き入力とリアルタイムの漢字認識を実現します。

![Moiwa Screenshot](screenshot.jpg)

## 特徴

* **Pure Emacs Lisp**: 外部プロセスへの依存がなく、Emacs のみで完結して動作します。
* **高速な認識処理**: 画数バケットによるインデックス化と事前正規化済みベクタ辞書により、数千字規模の辞書から瞬時に候補を抽出します。
* **快適な描画UI**: SVG のインプレース更新によりチラつきのない描画を実現。
* **通常モード・部首モード**: 筆順を考慮した通常の手書き認識に加えて、複数の部首を組み合わせた候補検索ができます。
* **候補のスナップ表示**: 候補選択時に、KanjiVG のストロークへキャンバス表示を切り替えられます。

名称は札幌市の「藻岩山」（もいわやま）に由来しています。
https://ja.wikipedia.org/wiki/%E8%97%BB%E5%B2%A9%E5%B1%B1_(%E6%9C%AD%E5%B9%8C%E5%B8%82)


## 必要環境

* GNU Emacs: SVG 表示およびマウスイベントが有効な GUI 環境
* マウス
* [KanjiVG](http://kanjivg.tagaini.net/) の SVG データ（辞書ビルド用）
* [KANJIDIC2](https://www.edrdg.org/kanjidic/kanjd2index_legacy.html) の xml データ（読み辞書ビルド用）

## インストール

ファイルを任意のディレクトリへ配置します。

```text
moiwa/
├── moiwa.el
├── moiwa-builder.el         # 漢字辞書の事前ビルドで使用。削除可
├── moiwa-dict.eld           # 事前ビルドで生成
├── moiwa-build-kanjidic2.el # 任意。読み辞書の事前ビルドで使用。削除可
├── moiwa-dict-readings.eld  # 任意。事前ビルドで生成
├── moiwa-build-emoji.el     # 任意。絵文字辞書の事前ビルドで使用。削除可
└── moiwa-dict-emoji.eld     # 任意。事前ビルドで生成
```

`moiwa.el` が Emacs の `load-path` から読み込めるように設定します。

```elisp
(add-to-list 'load-path "/path/to/moiwa")
(require 'moiwa)
```

## 漢字辞書の事前ビルド

初回使用の前に、KanjiVG の SVG データに基づき、辞書ファイル（`moiwa-dict.eld`）を生成する必要があります。

### 1. KanjiVG を取得する

KanjiVG の `main.zip` をダウンロードして展開します。

展開したディレクトリ内に、次のような `kanji` ディレクトリが生成されます。

```text
main/
└── kanji/
    ├── 00020.svg
    ├── 03002.svg
    ├── 04e00.svg
    └── ...
```

     * `kanjivg-20260714-main.zip` で試したところ、約6,700個の svg ファイルが置かれました。

### 2. ビルドプログラムをロードする

```elisp
(load "/path/to/moiwa/moiwa-builder.el")
```

または Emacs 上で次を実行します。

```text
M-x load-file RET /path/to/moiwa/moiwa-builder.el RET
```

### 3. 辞書を生成する

```elisp
M-x moiwa-build-dict RET
```

プロンプトが表示されたら、kanji ディレクトリを指定します。

完了すると `moiwa-dict.eld` が生成されます。

### 4. 読み辞書を生成する（任意）

同様に、`moiwa-build-kanjidic2.el` を用いて `kanjidic2.xml` を元に `moiwa-dict-readings.eld` を生成します。

### 5. 絵文字辞書を生成する（任意）

同様に、`moiwa-build-emoji.el` を用いて `moiwa-dict-emoji.eld` を生成します。
 - `NotoEmoji-Regular.ttf` は、利用者各位が Google Fonts からダウンロードしてください。
 - https://fonts.google.com/noto/specimen/Noto+Emoji (2026.11 時点で 886,572 byte)

## 設定例

```elisp
(add-to-list 'load-path "/path/to/moiwa")

(require 'moiwa)

;; 辞書ファイルの場所
(setq moiwa-dict-file "/path/to/moiwa/moiwa-dict.eld")

;; 任意；読み辞書、絵文字辞書
(let ((root "/path/to/moiwa/"))
  (setq moiwa-dict-readings-file (expand-file-name "moiwa-dict-readings.eld" root)
        moiwa-emoji-dict-file    (expand-file-name "moiwa-dict-emoji.eld"    root)))

;; キーバインド
(global-set-key (kbd "C-c m") #'moiwa)
```

## 使用方法

### 起動

ポイント位置にある文字を初期スナップ表示する通常モードで起動します。

```text
M-x moiwa 又は C-c m
```

部首モードで起動します（プレフィックス引数を付けて起動）。

```text
C-u M-x moiwa 又は C-u C-c m
```

### 通常モード

- 筆順に沿って完全一致画数を照合
- ストローク点ごとの距離でスコア算出し、候補上位を選択
- 候補不足時は画数差 `+1` / `-1` へフォールバック

- `Q:uit`: Moiwa を終了

- `E:moji`: 絵文字モードへ切り替え

- `C:lear`: 描画した文字をクリア

初期スナップ表示をクリア後、キャンバス内をマウスでドラッグすると画を追加できます（1画、2画．．．）。

候補をクリックすると、キャンバス描画へのスナップ表示とともに、元のバッファへ挿入します。

クリック時のキャンバス領域へのスナップ描画をやめるには、次の設定をしてください。

```elisp
(setq moiwa-snap-to-kanjivg nil)
```

### 絵文字モード

- 筆順を無視して照合

### 部首モード

- 選択した部首ストロークと手描きストロークを統合
- 部首候補は筆順を無視して照合
- 画数差 `0`、`+1`、`-1` を優先
- 不足時はより大きな画数差へ順次拡張

部首を選択すると、キャンバスへ部首のストロークが追加されます。続けてキャンバス内をマウスでドラッグして画を追加してください。

各分類には代表的な部首が表示され、複数の部首を組み合わせられます。

## ライセンスとクレジット

本プロジェクトは、辞書データとプログラムコードで異なるライセンスが適用されます。

### 辞書データ

- 辞書データ moiwa-dict.eld
  * 本ツールで生成される辞書データは、Ulrich Apel 氏による [KanjiVG](https://kanjivg.tagaini.net/) のストロークデータを基にしています。
  * KanjiVG のストロークデータは [Creative Commons Attribution-ShareAlike 3.0 Unported (CC BY-SA 3.0)](https://creativecommons.org/licenses/by-sa/3.0/) の条件で提供されています。
  * 生成される辞書データには、原データのライセンスに基づき、Creative Commons Attribution-Share Alike 3.0 (CC BY-SA 3.0) が適用されます。
  * Thanks to KanjiVG (Ulrich Apel)

- 読みデータ moiwa-dict-readings.eld
  * 本ツールで生成される読みデータは、[Electronic Dictionary Research and Development Group (EDRDG)](https://www.edrdg.org/) による [KANJIDIC2](https://www.edrdg.org/wiki/index.php/KANJIDIC_Project) の漢字辞書データを基にしています。
  * KANJIDIC2 のデータは [Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0)](https://creativecommons.org/licenses/by-sa/4.0/) の条件で提供されています。
  * 生成される読みデータには、原データのライセンスに基づき、Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0) が適用されます。
  * Thanks to KANJIDIC2 / Electronic Dictionary Research and Development Group (EDRDG)

- 絵文字辞書データ moiwa-dict-emoji.eld
  - 本ツールで生成される絵文字辞書データは、Google による [Noto Emoji](https://fonts.google.com/noto/specimen/Noto+Emoji)（`NotoEmoji-Regular.ttf`）のグリフ輪郭データを基にしています。
  - Noto Emoji のフォントデータは [SIL Open Font License 1.1 (OFL-1.1)](https://scripts.sil.org/OFL) の条件で提供されています。
  - 生成される絵文字辞書データには、原データのライセンスに基づき、SIL Open Font License 1.1 (OFL-1.1) が適用されます。
  - Thanks to Noto Emoji / Google

### プログラムコード

- プログラムコード (moiwa.el, moiwa-builder.el)
  * GNU General Public License v3.0 (GPL-3.0) の下で公開されています。
