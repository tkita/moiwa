;;; moiwa.el --- Pure Elisp Handwritten & Radical Kanji Recognition -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; Version: 0.1
;; Author: Tsuyoshi Kitamoto <tsuyoshi.kitamoto@gmail.com>
;; License: GPL-3.0-or-later
;; Package-Requires: ((emacs "30.1") (cl-lib "0.5"))

;;; Commentary:
;; ...

;;; Code:

(require 'cl-lib)
(require 'button)
(require 'dom)
(require 'subr-x)
(require 'xml)

;;;; カスタム変数・定数・フェイス
;;; グループ・基本設定・フレーム設定

(defgroup moiwa nil
  "Pure Elisp Handwritten & Radical Kanji Input (Moiwa)."
  :group 'convenience)

(defcustom moiwa-canvas-size 300
  "描画キャンバスのサイズ（ピクセル）"
  :type 'integer
  :group 'moiwa)

(defcustom moiwa-canvas-padding 16
  "部首スケーリング時にキャンバス周囲に確保する余白（ピクセル）"
  :type 'integer
  :group 'moiwa)

(defcustom moiwa-resample-points 24
  "各画をリサンプリングする点数"
  :type 'integer
  :group 'moiwa)

(defcustom moiwa-max-strokes 32
  "インデックス化する最大画数"
  :type 'integer
  :group 'moiwa)

(defcustom moiwa-radical-candidate-limit 7
  "部首モードで表示する候補の最大数"
  :type 'integer
  :group 'moiwa)

(defcustom moiwa-normal-candidate-limit 5
  "通常モードで表示する候補の最大数"
  :type 'integer
  :group 'moiwa)

(defcustom moiwa-dict-file (expand-file-name "moiwa-dict.eld" "~/moiwa/")
  "永続化された漢字辞書ファイルのパス"
  :type 'file
  :group 'moiwa)

(defcustom moiwa-kanjivg-dir nil
  "部首ストローク抽出用の KanjiVG SVG ディレクトリ（任意）"
  :type '(choice (const :tag "None" nil) directory)
  :group 'moiwa)

(defcustom moiwa-frame-background-color "#fdfde8"
  "子フレーム全体の背景色."
  :type 'color
  :group 'moiwa)

(defcustom moiwa-frame-foreground-color "#222222"
  "子フレーム内のテキスト文字色."
  :type 'color
  :group 'moiwa)

(defcustom moiwa-frame-extra-width 190
  "子フレームの横幅に追加する余白ピクセル数（フリンジ・境界線含む）."
  :type 'integer
  :group 'moiwa)

(defcustom moiwa-frame-extra-lines 21
  "キャンバス下部のテキスト表示用に確保する行数."
  :type 'integer
  :group 'moiwa)

(defcustom moiwa-radical-frame-extra-lines 8
  "部首モード時に子フレームへ加算する行数（7分類パレット＋余白）."
  :type 'integer
  :group 'moiwa)

(defcustom moiwa-frame-extra-height 10
  "子フレームの高さに追加する上下余白ピクセル数."
  :type 'integer
  :group 'moiwa)

(defcustom moiwa-snap-to-kanjivg t
  "候補選択時に辞書/KanjiVGのストロークデータにスナップ描画するかどうか。"
  :type 'boolean
  :group 'moiwa)

(defcustom moiwa-dict-readings-file
  (expand-file-name "moiwa-dict-readings.eld"
                    (if (and (boundp 'moiwa-dict-file) moiwa-dict-file)
                        (file-name-directory (expand-file-name moiwa-dict-file))
                      user-emacs-directory))
  "音読み・訓読み辞書ファイル（`moiwa-dict-readings.eld'）のパス."
  :type 'file
  :group 'moiwa)

;;; 部首パレット・抽出定義・ターゲット領域

(defcustom moiwa-radical-palette-specs
  '(("偏" . (("氵" . 3) ("亻" . 2) ("木" . 4) ("言" .  7) ("扌" .  3) ("糸" . 6) ("金" .  8) ("口" .  3)))
    ("旁" . (("頁" . 9) ("刂" . 2) ("攵" . 4) ("阝" .  3) ("貝" .  7) ("力" . 2) ("欠" .  4) ("鳥" . 11)))
    ("冠" . (("艹" . 3) ("宀" . 3) ("雨" . 8) ("穴" .  5) ("竹" .  6) ("爪" . 4) ("山" .  3) ("日" .  4)))
    ("脚" . (("儿" . 2) ("心" . 4) ("皿" . 5) ("灬" .  4) ("土" .  3) ("衣" . 6) ("女" .  3) ("子" .  3)))
    ("垂" . (("广" . 3) ("厂" . 2) ("疒" . 5) ("尸" .  3) ("气" .  4) ("戸" . 4) ("麻" . 11) ("鹿" . 11)))
    ("繞" . (("辶" . 3) ("廴" . 3) ("走" . 7) ("麦" .  7) ("鬼" . 10) ("風" . 9) ("是" .  9) ("毛" .  4)))
    ("構" . (("囗" . 3) ("門" . 8) ("匚" . 2) ("鬥" . 10) ("行" .  6) ("弋" . 3) ("戈" .  4) ("臣" .  7))))
  "各分類における頻出部首と期待画数の定義."
  :type '(alist :key-type string
                :value-type (alist :key-type string :value-type integer))
  :group 'moiwa)

(defconst moiwa-radical-extraction-specs
  '(("氵" . ((:source-kanji "海" :element "水" :position "left" :stroke-range (0 . 2))
             (:source-kanji "水" :stroke-range (0 . 2))))
    ("亻" . ((:source-kanji "休" :element "人" :position "left" :stroke-range (0 . 1))
             (:source-kanji "人" :stroke-range (0 . 1))))
    ("扌" . ((:source-kanji "打" :element "手" :position "left" :stroke-range (0 . 2))))
    ("刂" . ((:source-kanji "判" :element "刀" :position "right")
             (:source-kanji "刀" :stroke-range (0 . 1))))
    ("攵" . ((:source-kanji "政" :element "攴" :position "right" :stroke-range (5 . 8))))
    ("阝" . ((:source-kanji "陽" :element "阜" :position "left" :stroke-range (0 . 2))
             (:source-kanji "部" :element "邑" :position "right")))
    ("艹" . ((:source-kanji "花" :element "艸" :position "top" :stroke-range (0 . 2))
             (:source-kanji "蓮" :element "艸" :position "top")))
    ("宀" . ((:source-kanji "安" :element "宀" :position "top" :stroke-range (0 . 2))))
    ("儿" . ((:source-kanji "元" :element "儿" :position "bottom" :stroke-range (2 . 3))))
    ("灬" . ((:source-kanji "熱" :element "灬" :position "bottom")))
    ("广" . ((:source-kanji "店" :element "广" :position "tare" :stroke-range (0 . 2))))
    ("厂" . ((:source-kanji "厚" :element "厂" :position "tare" :stroke-range (0 . 1))))
    ("疒" . ((:source-kanji "病" :element "疒" :position "tare" :stroke-range (0 . 4))))
    ("尸" . ((:source-kanji "屋" :element "尸" :position "tare" :stroke-range (0 . 2))))
    ("气" . ((:source-kanji "気" :element "气" :position "tare" :stroke-range (0 . 3))))
    ("辶" . ((:source-kanji "道" :element "⻌" :position "nyo")
             (:source-kanji "道" :element "辵" :position "nyo")
             (:source-kanji "蓮" :stroke-range (8 . 10))))
    ("廴" . ((:source-kanji "建" :element "廴" :position "nyo" :stroke-range (5 . 7))))
    ("囗" . ((:source-kanji "国" :element "囗" :position "kamae")))
    ("匚" . ((:source-kanji "区" :element "匚" :position "kamae" :stroke-range (0 . 1))))
    ("鬥" . ((:source-kanji "闘" :element "鬥" :position "kamae")))

    ("糸" . ((:source-kanji "紙" :element "糸" :position "left" :stroke-range (0 . 5))
             (:source-kanji "紅" :element "糸" :position "left" :stroke-range (0 . 5))))
    ("金" . ((:source-kanji "銀" :element "金" :position "left" :stroke-range (0 . 7))
             (:source-kanji "鉄" :element "金" :position "left" :stroke-range (0 . 7))))
    ("口" . ((:source-kanji "呼" :element "口" :position "left" :stroke-range (0 . 2))
             (:source-kanji "味" :element "口" :position "left" :stroke-range (0 . 2))))
    ("木" . ((:source-kanji "休" :element "木" :position "right")
             (:source-kanji "村" :element "木" :position "left" :stroke-range (0 . 3))))
    ("言" . ((:source-kanji "話" :element "言" :position "left" :stroke-range (0 . 6))
             (:source-kanji "語" :element "言" :position "left" :stroke-range (0 . 6))))
    ("貝" . ((:source-kanji "財" :element "貝" :position "left" :stroke-range (0 . 6))
             (:source-kanji "則" :element "貝" :position "left" :stroke-range (0 . 6))))
    ("頁" . ((:source-kanji "順" :element "頁" :position "right")
             (:source-kanji "頭" :element "頁" :position "right")))
    ("鳥" . ((:source-kanji "鳴" :element "鳥" :position "right")
             (:source-kanji "鳩" :element "鳥" :position "right")))
    ("欠" . ((:source-kanji "次" :element "欠" :position "right")
             (:source-kanji "欲" :element "欠" :position "right")))
    ("力" . ((:source-kanji "動" :element "力" :position "right")
             (:source-kanji "助" :element "力" :position "right")))
    ("竹" . ((:source-kanji "箱" :element "竹" :position "top" :stroke-range (0 . 5))))
    ("雨" . ((:source-kanji "雪" :element "雨" :position "top" :stroke-range (0 . 7))))
    ("穴" . ((:source-kanji "空" :element "穴" :position "top" :stroke-range (0 . 4))))
    ("心" . ((:source-kanji "思" :element "心" :position "bottom")))
    ("皿" . ((:source-kanji "盆" :element "皿" :position "bottom")))
    ("土" . ((:source-kanji "型" :element "土" :position "bottom"))))
  "Fallback extraction rules for non-standalone radicals from KanjiVG.")

(defconst moiwa-category-target-rect
  '(("偏" . (0.05 0.06 0.44 0.94))   ; 左側に配置（右側に旁を書く余白を確保）
    ("旁" . (0.48 0.06 0.95 0.94))   ; 右側に配置
    ("冠" . (0.08 0.05 0.92 0.44))   ; 上側に配置（下側に脚を書く余白を確保）
    ("脚" . (0.08 0.48 0.92 0.95))   ; 下側に配置
    ("垂" . (0.06 0.06 0.94 0.94))   ; 左上から覆う（内部に追記可能）
    ("繞" . (0.06 0.06 0.94 0.94))   ; 左下から包む（右上に追記可能）
    ("構" . (0.06 0.06 0.94 0.94)))  ; 外枠として配置（内部に追記可能）
  "分類ごとのキャンバス内ターゲット配置領域 (x0 y0 x1 y1) の比率定義.")

;;; フェイス定義

(defface moiwa-candidate-face
  '((t
     :inherit   default
     :underline nil
     :height    1.3
     :weight    bold))
  "Moiwaの変換候補に適用するフェイス."
  :group 'moiwa)

(defface moiwa-palette-category-face
  '((t
     :inherit font-lock-keyword-face
     :weight  bold))
  "部首パレットの分類ラベル用フェイス."
  :group 'moiwa)

(defface moiwa-palette-radical-face
  '((t
     :inherit button
     :box (:line-width (1 . -1)
           :style released-button)))
  "部首パレットの各部首ボタン用フェイス."
  :group 'moiwa)

;;; 絵文字モード設定

(defcustom moiwa-emoji-dict-file
  (expand-file-name "moiwa-dict-emoji.eld" user-emacs-directory)
  "Noto Emoji フォントから生成した絵文字ストローク辞書のパス."
  :type 'file
  :group 'moiwa)

(defcustom moiwa-emoji-font-family "Noto Emoji, sans-serif"
  "SVG <text> スナップ表示時に使用する絵文字フォントファミリー."
  :type 'string
  :group 'moiwa)

;;;; バッファ・フレーム・UI 状態管理
;;; 状態変数・バッファローカル変数

(defvar moiwa--mode-type 'normal
  "現在のモード: `normal'（通常モード）または `radical'（部首モード）.")

(defvar moiwa--frame nil
  "Moiwaの手書き入力用子フレーム")

(defvar moiwa--target-char nil
  "Moiwa起動時にポイント位置にあった元の文字。")

(defvar moiwa--target-window nil
  "Moiwaを呼び出した元のウィンドウを保持する変数.")

(defvar moiwa--radical-strokes nil
  "部首モードで選択された部首ストローク群（部首追加ごとに全体を再スケーリング）.")

(defvar moiwa--selected-radicals nil
  "選択された (CATEGORY . RADICAL) のリスト.")

(defvar moiwa-strokes nil
  "現在描画中の手書きストロークリスト")

(defvar moiwa-current-stroke nil
  "現在ドラッグ中の1画の座標リスト")

(defvar moiwa-dict-by-strokes nil
  "画数ごとに事前正規化済みデータを格納するベクタ。
要素は ((char . norm-strokes-vec) ...) のリスト。")

(defvar moiwa--dict-loaded nil
  "辞書がロード済みかどうかのフラグ")

(defvar moiwa--kanjivg-dom-cache (make-hash-table :test 'equal)
  "KanjiVG DOM のキャッシュ")

(defvar-local moiwa--canvas-image nil
  "バッファで再利用するSVG画像オブジェクト")

(defvar-local moiwa--status-marker nil
  "ステータステキスト開始位置のマーカー")

(defvar moiwa--svg-paths-table nil
  "文字ごとの KanjiVG SVG <path> の d 文字列リストを保持するハッシュテーブル.")

(defvar moiwa--snapped-svg-paths nil
  "スナップ表示中の KanjiVG SVG パス文字列 (d) のリスト.")

(defvar moiwa--snapped-char nil
  "スナップ表示中の対象文字（文字列または文字コード）.")

(defvar moiwa--readings-table nil
  "読み込んだ音訓データ（文字キー文字列 -> (:on (...) :kun (...))）を保持する内部テーブル.
`moiwa-dict-readings.eld' が存在しない場合は `nil'.")

(defvar moiwa--readings-loaded nil
  "`moiwa-dict-readings.eld' の読み込み試行済みフラグ.")

(defvar moiwa-dict-emoji nil
  "絵文字手書きストローク辞書データ.")

(defvar-local moiwa--use-emoji-dict nil
  "現在の Moiwa バッファで絵文字辞書を一時使用するかどうか.")

(defvar moiwa--snapped-emoji-char nil
  "絵文字モードでスナップ表示中の対象文字（SVG <text> 描画用）.")

;;; バッファ・子フレーム・モード初期化

(defvar moiwa-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map [down-mouse-1]        #'moiwa-mouse-down)
    (define-key map [double-down-mouse-1] #'moiwa-mouse-down)
    (define-key map [triple-down-mouse-1] #'moiwa-mouse-down)

    (define-key map (kbd "c") #'moiwa-clear)
    (define-key map (kbd "u") #'moiwa-undo)
    (define-key map (kbd "q") #'moiwa-quit)
    (define-key map (kbd "a") #'moiwa-animate)
    (define-key map (kbd "e") #'moiwa-toggle-emoji-mode)

    (dolist (key '(
                   [drag-mouse-1]        [mouse-1]
                   [double-drag-mouse-1] [double-mouse-1]
                   [triple-drag-mouse-1] [triple-mouse-1]

                   [mouse-4]  [mouse-5]
                   [wheel-up] [wheel-down]
                   [C-v]      [M-v]))
      (define-key map key #'ignore))
    map))

(define-derived-mode moiwa-mode special-mode "Moiwa"
  "手書き漢字入力モード")

(defun moiwa--apply-mode-keymap ()
  "モードに応じて u キーのバインドを切り替える."
  (if (eq moiwa--mode-type 'radical)
      (define-key moiwa-mode-map (kbd "u") 'ignore)
    (define-key moiwa-mode-map (kbd "u") #'moiwa-undo)))

(defun moiwa--setup-buffer (&optional preserve-strokes)
  "手書き入力用の *Moiwa* バッファを準備して返す。"
  (let ((buf (get-buffer-create " *Moiwa*")))
    (with-current-buffer buf
      (moiwa-mode)
      (moiwa--apply-mode-keymap)
      (setq-local mode-line-format      nil
                  scroll-margin         0
                  scroll-conservatively 101
                  auto-window-vscroll   nil
                  maximum-scroll-margin 0
                  cursor-type           nil
                  truncate-lines        t
                  moiwa--canvas-image   nil
                  moiwa--use-emoji-dict nil)
      (unless preserve-strokes
        (setq moiwa--radical-strokes   nil
              moiwa--selected-radicals nil
              moiwa-strokes            nil
              moiwa-current-stroke     nil)))
    buf))

(defun moiwa--create-child-frame (parent-frame)
  "PARENT-FRAME の上に手書き入力用の子フレームを生成して返す。"
  (make-frame
   `((name                   . "*Moiwa-Frame*")
     (parent-frame           . ,parent-frame)
     (child-frame-parent     . ,parent-frame)
     (background-color       . ,moiwa-frame-background-color)
     (foreground-color       . ,moiwa-frame-foreground-color)
     (min-width              . 0)
     (min-height             . 0)
     (minibuffer             . nil)
     (vertical-scroll-bars   . nil)
     (horizontal-scroll-bars . nil)
     (left-fringe            . 0)
     (right-fringe           . 0)
     (tool-bar-lines         . 0)
     (menu-bar-lines         . 0)
     (tab-bar-lines          . 0)
     (border-width           . 2)
     (visibility             . nil))))

;;; 部首パレット・候補選択・表示補助

(defun moiwa--select-radical (cat radical)
  "分類 CAT の部首 RADICAL を追加し、全選択部首の統合ターゲット領域へ縦横比維持で再スケーリングする."
  (when (eq moiwa--mode-type 'radical)
    (let ((new-strokes (moiwa--resolve-radical-strokes radical)))
      (if (null new-strokes)
          (message "Moiwa: 部首「%s」のストロークを取得できませんでした" radical)

        (setq moiwa--selected-radicals
              (append moiwa--selected-radicals (list (cons cat radical))))
        (let* ((all-raw (cl-loop for (_c . r) in moiwa--selected-radicals
                                 append (moiwa--resolve-radical-strokes r)))
               (rect (moiwa--combined-target-rect
                      (mapcar #'car moiwa--selected-radicals))))
          (setq moiwa--radical-strokes (moiwa--scale-strokes-to-rect all-raw rect)))
        (moiwa--render)))))

(defun moiwa--insert-radical-palette ()
  "7分類 × 8部首のクリッカブルなパレットを常時表示する."
  (dolist (entry moiwa-radical-palette-specs)
    (let* ((cat      (car entry))
           (radicals (mapcar #'car (cdr entry)))
           (buttons
            (mapcar (lambda (rad)
                      (let ((c cat) (r rad))
                        (propertize
                         (buttonize rad
                                    (lambda (_)
                                      (moiwa--select-radical c r))
                                    rad)
                         'face 'moiwa-palette-radical-face)))
                    radicals)))
      (insert (propertize (format "%s: " cat)
                          'face 'moiwa-palette-category-face)
              (string-join buttons " ")
              "\n")))
  (insert "\n"))

(defun moiwa--select-candidate (kanji)
  "選択された候補 KANJI を元のウィンドウに挿入し、必要ならスナップ表示する."
  (when (window-live-p moiwa--target-window)
    (with-selected-window moiwa--target-window
      (insert kanji)))

  (when moiwa-snap-to-kanjivg
    (if moiwa--use-emoji-dict
        (progn
          (setq moiwa--selected-radicals   nil
                moiwa--radical-strokes     nil
                moiwa-strokes              nil
                moiwa-current-stroke       nil
                moiwa--snapped-svg-paths   nil
                moiwa--snapped-emoji-char  kanji
                moiwa--snapped-char        kanji
                moiwa--canvas-image        nil)
          (moiwa--render))
      (let* ((svg-d-list (moiwa--get-svg-paths-for-char kanji))
             (snapped-strokes (moiwa--get-perfect-strokes kanji)))
        (setq moiwa--snapped-emoji-char nil)
        (cond
         (svg-d-list
          (setq moiwa--selected-radicals nil
                moiwa--radical-strokes   nil
                moiwa-strokes            nil
                moiwa-current-stroke     nil
                moiwa--snapped-svg-paths svg-d-list
                moiwa--snapped-char      kanji
                moiwa--canvas-image      nil)
          (moiwa--render))

         (snapped-strokes
          (setq moiwa--selected-radicals nil
                moiwa--radical-strokes   nil
                moiwa-strokes            snapped-strokes
                moiwa-current-stroke     nil
                moiwa--snapped-svg-paths nil
                moiwa--snapped-char      kanji
                moiwa--canvas-image      nil)
          (moiwa--render)))))))

(defun moiwa--display-stroke-count ()
  "現在表示中のストローク（またはスナップSVGパス）の画数を返す."
  (cond
   (moiwa--snapped-svg-paths (length moiwa--snapped-svg-paths))
   (t                        (length (moiwa--active-strokes)))))

;;; 文字詳細・エンコーディング整形

(defun moiwa--format-jis-kuten (code)
  "JIS X 0208 のコードポイント CODE から「区・点」文字列を返す。"
  (when code
    (let ((ku  (- (ash    code  -8) 32))
          (ten (- (logand code 255) 32)))
      (format "%d区%d点" ku ten))))

(defun moiwa--bytes-to-hex (str coding)
  "文字列 STR を CODING でエンコードし、16進数バイト列に変換する."
  (let ((encoded (encode-coding-string str coding)))
    (if encoded
        (concat "#x" (mapconcat (lambda (b)
                                  (format "%02X" b))
                                encoded ""))
      "なし")))

(defun moiwa--format-reading-values (readings)
  "読みリスト READINGS を表示用文字列へ整形する. 空の場合は \"---\" を返す."
  (if (and (listp readings) readings)
      (mapconcat (lambda (r)
                   (replace-regexp-in-string "\\." "=" r))
                 readings
                 "\u3000")
    "---"))

(defun moiwa--char-detail-block (char)
  "CHAR のメタデータを整形した複数行テキストで返す."
  (if (not char)
      "\n\n\n\n\n\n\n\n"
    (moiwa--load-readings-if-exists)
    (let* ((code      (if (characterp char)
                          char
                        (string-to-char (format "%s" char))))
           (str       (char-to-string code))
           (name      (or (get-char-code-property code 'name)
                          "UNKNOWN"))
           (jis0208   (encode-char code 'japanese-jisx0208))
           (jis-info  (cond
                       (jis0208 (format "0208=0x%04X (%s)" jis0208 (moiwa--format-jis-kuten jis0208)))
                       (t       "JIS外")))
           (sjis      (moiwa--bytes-to-hex str 'shift_jis))
           (euc       (moiwa--bytes-to-hex str 'euc-jp))
           (entry     (and moiwa--readings-table
                           (gethash str moiwa--readings-table)))
           (on-str    (if entry
                          (moiwa--format-reading-values (plist-get entry :on))
                        "---"))
           (kun-str   (if entry
                          (moiwa--format-reading-values (plist-get entry :kun))
                        "---")))
      (apply #'concat
             (delq nil
                   (list
                    (propertize "-----\n" 'face 'shadow)
                    (format " 文字 : %c (U+%04X / #d%d)\n" code code code)
                    (when moiwa--readings-table
                      (concat
                       (format "   音 : %s\n" on-str)
                       (format "   訓 : %s\n" kun-str)))
                    (format " 名称 : %s\n" name)
                    (format " JIS  : %s\n" jis-info)
                    (format " SJIS : %s\n" sjis)
                    (format " EUC  : %s\n" euc)
                    (propertize "-----\n" 'face 'shadow)))))))

(defun moiwa--char-at-point ()
  "ポイント位置の文字を取得する。"
  (if (eobp)
      nil
    (char-after (point))))

(defun moiwa--effective-extra-lines ()
  "現在モードに応じた子フレーム加算行数を返す."
  (if (eq moiwa--mode-type 'radical)
      (+ moiwa-frame-extra-lines moiwa-radical-frame-extra-lines)
    moiwa-frame-extra-lines))

;;;; 辞書読み込み・キャッシュ管理
;;; 辞書・読み・絵文字辞書のロード

(defun moiwa-load-dict ()
  "事前正規化済みの辞書ファイルを高速ロードする"
  (if (not (file-exists-p moiwa-dict-file))
      (user-error "辞書ファイルが見つかりません (%s)。M-x moiwa-build-dict を実行してください"
                  moiwa-dict-file)

    (with-temp-buffer
      (insert-file-contents moiwa-dict-file)
      (let ((loaded (read (current-buffer))))
        (setq moiwa-dict-by-strokes (plist-get loaded :data)
              moiwa--svg-paths-table (let ((tbl (plist-get loaded :svg-paths)))
                                       (and (hash-table-p tbl) tbl)))))
    (setq moiwa--dict-loaded t)
    (message "moiwa: 辞書ロード...done")
    ))

(defun moiwa--load-readings-if-exists (&optional force)
  "`moiwa-dict-readings.eld' が存在すれば読み込み、`moiwa--readings-table' に保持する."
  (when (or force (not moiwa--readings-loaded))
    (setq moiwa--readings-loaded t
          moiwa--readings-table  nil)
    (when (and moiwa-dict-readings-file
               (file-exists-p   moiwa-dict-readings-file)
               (file-readable-p moiwa-dict-readings-file))
      (let ((tbl (make-hash-table :test 'equal))
            (coding-system-for-read 'utf-8))
        (with-temp-buffer
          (insert-file-contents moiwa-dict-readings-file)
          (goto-char (point-min))
          (let ((entries (condition-case nil
                             (read (current-buffer))
                           (error nil))))
            (when (listp entries)
              (dolist (entry entries)
                (when (and (consp entry) (stringp (car entry)))
                  (puthash (car entry) (cdr entry) tbl))))))
        (setq moiwa--readings-table tbl))))
  moiwa--readings-table)

(defun moiwa--active-dict-by-strokes ()
  "現在のモードに応じた画数ベクタ辞書を返す."
  (if (and moiwa--use-emoji-dict moiwa-dict-emoji)
      moiwa-dict-emoji
    moiwa-dict-by-strokes))

(defun moiwa--ensure-emoji-dict ()
  "`moiwa-dict-emoji' が未ロードならファイルから読み込む."
  (unless moiwa-dict-emoji
    (when (and moiwa-emoji-dict-file
               (file-exists-p moiwa-emoji-dict-file))
      (let ((coding-system-for-read 'utf-8))
        (with-temp-buffer
          (insert-file-contents moiwa-emoji-dict-file)
          (goto-char (point-min))
          (let ((data (condition-case nil
                          (read (current-buffer))
                        (error nil))))
            (when (vectorp data)
              (setq moiwa-dict-emoji data)))))))
  moiwa-dict-emoji)

(defun moiwa--get-emoji-strokes (char)
  "絵文字辞書から CHAR のストローク座標（キャンバス座標系）を復元して返す."
  (when (and char moiwa-dict-emoji)
    (let* ((target-str (moiwa--char-to-key-string char))
           (entry      (cl-loop for bucket across moiwa-dict-emoji
                                thereis (cl-find-if (lambda (item)
                                                      (equal (moiwa--char-to-key-string (car item))
                                                             target-str))
                                                    bucket))))
      (when (and entry (cdr entry))
        (let* ((norm-vec (cdr entry))
               (sz       (float moiwa-canvas-size))
               (pad      (max 0.0 (float moiwa-canvas-padding)))
               (avail    (max 1.0 (- sz (* 2.0 pad)))))
          (cl-loop for stroke across norm-vec
                   collect (cl-loop for pt across stroke
                                    collect (cons (+ pad (* (car pt) avail))
                                                  (+ pad (* (cdr pt) avail))))))))))

;;; KanjiVG パス抽出・ストローク復元

(defun moiwa--kanjivg-file-for-kanji (kanji)
  "KANJI に対応する KanjiVG SVG ファイルパスを返す."
  (when-let* ((dir      moiwa-kanjivg-dir)
              ((stringp kanji))
              ((=       (length kanji) 1))
              (cp       (aref kanji 0))
              (path     (expand-file-name (format "%05x.svg" cp) dir))
              ((file-exists-p path)))
    path))

(defun moiwa--parse-kanjivg-dom (kanji)
  "KANJI の KanjiVG DOM を取得（キャッシュ利用）."
  (or (gethash kanji moiwa--kanjivg-dom-cache)
      (let ((file (moiwa--kanjivg-file-for-kanji kanji)))
        (when file
          (let ((dom (with-temp-buffer
                       (insert-file-contents file)
                       (libxml-parse-xml-region (point-min) (point-max)))))
            (puthash kanji dom moiwa--kanjivg-dom-cache)
            dom)))))

(defun moiwa--sample-svg-path-d (d &optional samples)
  "SVG path の d 属性文字列を (X . Y) 座標列へ変換する."
  (let ((num-samples (or samples 12))
        (pos         0)
        (len         (length d))
        (cur-x       0.0)
        (cur-y       0.0)
        (start-x     0.0)
        (start-y     0.0)
        cmd pts)
    (cl-labels
        ((skip-ws ()
           (while (and (< pos len)
                       (memq (aref d pos) '(?\s ?\t ?\n ?\r ?,)))
             (setq pos (1+ pos))))
         (read-num ()
           (skip-ws)
           (let ((start pos))
             (when (and (< pos len) (memq (aref d pos) '(?+ ?-)))
               (setq pos (1+ pos)))
             (while (and (< pos len)
                         (let ((ch (aref d pos)))
                           (or (and (>= ch ?0) (<= ch ?9))
                               (= ch ?.))))
               (setq pos (1+ pos)))
             (when (and (< pos len) (memq (aref d pos) '(?e ?E)))
               (setq pos (1+ pos))
               (when (and (< pos len) (memq (aref d pos) '(?+ ?-)))
                 (setq pos (1+ pos)))
               (while (and (< pos len)
                           (>= (aref d pos) ?0)
                           (<= (aref d pos) ?9))
                 (setq pos (1+ pos))))
             (when (> pos start)
               (string-to-number (substring d start pos)))))
         (push-pt (x y)
           (let ((pair (cons (float x) (float y))))
             (unless (and pts
                          (let ((last (car pts)))
                            (and (< (abs (- (car last) (car pair))) 1e-4)
                                 (< (abs (- (cdr last) (cdr pair))) 1e-4))))
               (push pair pts))))
         (cubic (p0 p1 p2 p3 tv)
           (let* ((u  (- 1.0 tv))
                  (tt (* tv tv))
                  (uu (* u u)))
             (+ (* uu u p0)
                (* 3.0 uu tv p1)
                (* 3.0 u tt p2)
                (* tt tv p3))))
         (quad (p0 p1 p2 tv)
           (let ((u (- 1.0 tv)))
             (+ (* u u p0)
                (* 2.0 u tv p1)
                (* tv tv p2)))))
      (while (< pos len)
        (skip-ws)
        (when (< pos len)
          (let ((ch (aref d pos)))
            (cond
             ((or (and (>= ch ?A) (<= ch ?Z))
                  (and (>= ch ?a) (<= ch ?z)))
              (setq cmd ch pos (1+ pos)))
             ((not cmd)
              (setq pos (1+ pos)))))
          (pcase cmd
            ((or ?M ?m)
             (let ((rel (= cmd ?m))
                   (first t))
               (while (let ((nx (read-num))
                            (ny (read-num)))
                        (when (and nx ny)
                          (setq cur-x (if rel (+ cur-x nx) nx)
                                cur-y (if rel (+ cur-y ny) ny))
                          (when first
                            (setq start-x cur-x start-y cur-y first nil))
                          (push-pt cur-x cur-y)
                          (setq cmd (if rel ?l ?L))
                          t)))))
            ((or ?L ?l)
             (let ((rel (= cmd ?l))
                   (nx (read-num))
                   (ny (read-num)))
               (when (and nx ny)
                 (setq cur-x (if rel (+ cur-x nx) nx)
                       cur-y (if rel (+ cur-y ny) ny))
                 (push-pt cur-x cur-y))))
            ((or ?H ?h)
             (let ((rel (= cmd ?h))
                   (nx (read-num)))
               (when nx
                 (setq cur-x (if rel (+ cur-x nx) nx))
                 (push-pt cur-x cur-y))))
            ((or ?V ?v)
             (let ((rel (= cmd ?v))
                   (ny (read-num)))
               (when ny
                 (setq cur-y (if rel (+ cur-y ny) ny))
                 (push-pt cur-x cur-y))))
            ((or ?C ?c)
             (let ((rel (= cmd ?c))
                   (x1 (read-num)) (y1 (read-num))
                   (x2 (read-num)) (y2 (read-num))
                   (x3 (read-num)) (y3 (read-num)))
               (when (and x1 y1 x2 y2 x3 y3)
                 (let ((sx0 cur-x)
                       (sy0 cur-y)
                       (sx1 (if rel (+ cur-x x1) x1))
                       (sy1 (if rel (+ cur-y y1) y1))
                       (sx2 (if rel (+ cur-x x2) x2))
                       (sy2 (if rel (+ cur-y y2) y2))
                       (sx3 (if rel (+ cur-x x3) x3))
                       (sy3 (if rel (+ cur-y y3) y3)))
                   (dotimes (i num-samples)
                     (let ((tv (/ (float (1+ i)) (float num-samples))))
                       (push-pt (cubic sx0 sx1 sx2 sx3 tv)
                                (cubic sy0 sy1 sy2 sy3 tv))))
                   (setq cur-x sx3 cur-y sy3)))))
            ((or ?Q ?q)
             (let ((rel (= cmd ?q))
                   (x1 (read-num)) (y1 (read-num))
                   (x2 (read-num)) (y2 (read-num)))
               (when (and x1 y1 x2 y2)
                 (let ((sx0 cur-x) (sy0 cur-y)
                       (sx1 (if rel (+ cur-x x1) x1))
                       (sy1 (if rel (+ cur-y y1) y1))
                       (sx2 (if rel (+ cur-x x2) x2))
                       (sy2 (if rel (+ cur-y y2) y2)))
                   (dotimes (i num-samples)
                     (let ((tv (/ (float (1+ i)) (float num-samples))))
                       (push-pt (quad sx0 sx1 sx2 tv)
                                (quad sy0 sy1 sy2 tv))))
                   (setq cur-x sx2 cur-y sy2)))))
            ((or ?Z ?z)
             (setq cur-x start-x cur-y start-y)
             (push-pt cur-x cur-y)
             (setq cmd nil))
            (_
             (unless (read-num)
               (setq pos (1+ pos))))))))
    (nreverse pts)))

(defun moiwa--extract-kanji-all-strokes (kanji)
  "KanjiVG DOM から KANJI の全ストロークを抽出する."
  (when-let* ((dom   (moiwa--parse-kanjivg-dom kanji))
              (paths (dom-by-tag dom 'path)))
    (cl-loop for p in paths
             for d = (dom-attr p 'd)
             when (and (stringp d) (not (string-blank-p d)))
             for pts = (moiwa--sample-svg-path-d (string-trim d))
             when (>= (length pts) 2)
             collect pts)))

(defun moiwa--find-matching-groups (node element position)
  "NODE 配下で ELEMENT (`kvg:element`) と POSITION (`kvg:position`) に一致する `<g>' を探す."
  (let (matches)
    (cl-labels
        ((walk (n)
           (when (consp n)
             (when (and (eq (dom-tag n) 'g)
                        (or (null element)
                            (equal (dom-attr n 'kvg:element) element))
                        (or (null position)
                            (equal (dom-attr n 'kvg:position) position)))
               (push n matches))
             (dolist (child (dom-children n))
               (walk child)))))
      (walk node))
    (nreverse matches)))

(defun moiwa--extract-strokes-from-spec (spec)
  "抽出ルール SPEC に従って KanjiVG からストロークを抽出する."
  (when-let* ((src (plist-get spec :source-kanji))
              (dom (moiwa--parse-kanjivg-dom src)))
    (let ((elem  (plist-get spec :element))
          (pos   (plist-get spec :position))
          (range (plist-get spec :stroke-range)))
      (cond
       ((or elem pos)
        (let ((tagged
               (cl-loop
                for g in (moiwa--find-matching-groups dom elem pos)
                append (cl-loop
                        for p in (dom-by-tag g 'path)
                        for d = (dom-attr p 'd)
                        when (and (stringp d) (not (string-blank-p d)))
                        for pts = (moiwa--sample-svg-path-d (string-trim d))
                        when (>= (length pts) 2)
                        collect (cons (or (dom-attr p 'id) "") pts)))))
          (mapcar #'cdr
                  (cl-sort tagged #'string< :key #'car))))

       ((consp range)
        (when-let* ((all   (moiwa--extract-kanji-all-strokes src))
                    (start (car range))
                    (end   (cdr range))
                    ((and (integerp start) (integerp end)
                          (>= start 0) (< end (length all)) (<= start end))))
          (cl-subseq all start (1+ end))))))))

(defun moiwa--get-perfect-strokes (char)
  "辞書または KanjiVG から CHAR のストローク座標を復元して返す."
  (when char
    (let* ((target-str (cond
                        ((stringp char)    char)
                        ((numberp char)    (char-to-string char))
                        ((characterp char) (char-to-string char))
                        (t                 (format "%s" char))))
           (entry (and moiwa-dict-by-strokes
                       (cl-loop for bucket across moiwa-dict-by-strokes
                                thereis (cl-find-if
                                         (lambda (item)
                                           (let ((k (car item)))
                                             (equal (cond
                                                     ((stringp k)    k)
                                                     ((numberp k)    (char-to-string k))
                                                     ((characterp k) (char-to-string k))
                                                     (t              (format "%s" k)))
                                                    target-str)))
                                         bucket)))))
      (if (and entry (cdr entry))
          (let ((norm-strokes-vec (cdr entry)))
            (cl-loop for stroke across norm-strokes-vec
                     collect (cl-loop for pt across stroke
                                      collect (cons (* (car pt) moiwa-canvas-size)
                                                    (* (cdr pt) moiwa-canvas-size)))))
        (let ((kvg-strokes (moiwa--extract-kanji-all-strokes target-str)))
          (when kvg-strokes
            (moiwa--scale-strokes-to-canvas kvg-strokes moiwa-canvas-size 0)))))))

(defun moiwa--expected-radical-strokes (radical)
  "RADICAL の期待画数を `moiwa-radical-palette-specs' から返す. 未定義なら nil."
  (cl-loop for (_cat . items) in moiwa-radical-palette-specs
           thereis (cdr (assoc radical items))))

;;;; ストローク正規化・マッチング
;;; リサンプリング・正規化・座標スケーリング

(defsubst moiwa--distance (p1 p2)
  "2点間のユークリッド距離（インライン展開）"
  (let ((dx (- (car p1) (car p2)))
        (dy (- (cdr p1) (cdr p2))))
    (sqrt (+ (* dx dx) (* dy dy)))))

(defun moiwa--path-length (pts)
  (cl-loop for (p1 . rest) on pts
           while rest
           sum (moiwa--distance p1 (car rest))))

(defun moiwa--resample (pts n)
  (if (< (length pts) 2)
      (make-list n (car pts))
    (let* ((total-len (moiwa--path-length pts))
           (interval  (/ (float total-len) (1- n)))
           (dist-acc  0.0)
           (new-pts   (list (car pts)))
           (curr-pts  (copy-sequence pts)))
      (if (<= interval 0.0)
          (make-list n (car pts))
        (while (and (cdr curr-pts) (< (length new-pts) n))
          (let* ((p1 (car curr-pts))
                 (p2 (cadr curr-pts))
                 (d  (moiwa--distance p1 p2)))
            (if (>= (+ dist-acc d) interval)
                (let* ((ratio (/ (- interval dist-acc) d))
                       (nx (+ (car p1) (* ratio (- (car p2) (car p1)))))
                       (ny (+ (cdr p1) (* ratio (- (cdr p2) (cdr p1)))))
                       (np (cons nx ny)))
                  (push np new-pts)
                  (let ((rest (cdr curr-pts)))
                    (setq curr-pts (cons np rest)))
                  (setq dist-acc 0.0))
              (setq dist-acc (+ dist-acc d))
              (pop curr-pts))))
        (while (< (length new-pts) n)
          (push (car (last pts)) new-pts))
        (nreverse new-pts)))))

(defun moiwa--strokes-bbox (strokes)
  "STROKES のバウンディングボックス (:min-x ... :min-y ... :max-x ... :max-y ...) を返す."
  (let ((min-x 1e9) (max-x -1e9)
        (min-y 1e9) (max-y -1e9)
        (found nil))
    (dolist (stroke strokes)
      (dolist (pt stroke)
        (let ((x (float (car pt)))
              (y (float (cdr pt))))
          (setq found t)
          (when (< x min-x) (setq min-x x))
          (when (> x max-x) (setq max-x x))
          (when (< y min-y) (setq min-y y))
          (when (> y max-y) (setq max-y y)))))
    (when found
      (list :min-x min-x :min-y min-y :max-x max-x :max-y max-y))))

(defun moiwa--normalize-strokes (strokes)
  "ストローク群を [0.0, 1.0] に正規化し、高速照合用のベクタのベクタへ変換する"
  (let ((bbox (moiwa--strokes-bbox strokes)))
    (when bbox
      (let* ((min-x (plist-get bbox :min-x))
             (max-x (plist-get bbox :max-x))
             (min-y (plist-get bbox :min-y))
             (max-y (plist-get bbox :max-y))
             (size  (float (max (- max-x min-x) (- max-y min-y) 1.0)))
             (inv-size (/ 1.0 size))
             (stroke-vec (make-vector (length strokes) nil)))
        (cl-loop for stroke in strokes
                 for i from 0
                 do
                 (let* ((resampled (moiwa--resample stroke moiwa-resample-points))
                        (pt-vec (make-vector moiwa-resample-points nil)))
                   (cl-loop for pt in resampled
                            for j from 0
                            do
                            (aset pt-vec j
                                  (cons (* (- (car pt) min-x) inv-size)
                                        (* (- (cdr pt) min-y) inv-size))))
                   (aset stroke-vec i pt-vec)))
        stroke-vec))))

(defun moiwa--scale-strokes-to-canvas (strokes &optional canvas-size padding)
  "STROKES を縦横比を保ったまま CANVAS-SIZE 内（PADDING 考慮）へスケーリングして中央配置する."
  (let ((bbox (moiwa--strokes-bbox strokes)))
    (when bbox
      (let* ((sz      (float (or canvas-size moiwa-canvas-size)))
             (pad     (float (or padding     moiwa-canvas-padding)))
             (avail   (max (- sz (* 2.0 pad)) 1.0))
             (min-x   (plist-get bbox :min-x))
             (max-x   (plist-get bbox :max-x))
             (min-y   (plist-get bbox :min-y))
             (max-y   (plist-get bbox :max-y))
             (w       (max (- max-x min-x) 1e-6))
             (h       (max (- max-y min-y) 1e-6))
             (scale   (/ avail (max w h)))
             (drawn-w (* w scale))
             (drawn-h (* h scale))
             (ox      (+ pad (/ (- avail drawn-w) 2.0)))
             (oy      (+ pad (/ (- avail drawn-h) 2.0))))

        (mapcar (lambda (stroke)
                  (mapcar (lambda (pt)
                            (cons (+ ox (* (- (float (car pt)) min-x) scale))
                                  (+ oy (* (- (float (cdr pt)) min-y) scale))))
                          stroke))
                strokes)))))

(defun moiwa--active-strokes ()
  "照合対象となる現在のストローク群を返す."
  (pcase moiwa--mode-type
    ('radical (append moiwa--radical-strokes moiwa-strokes))
    (_ moiwa-strokes)))

(defun moiwa--combined-target-rect (categories)
  "選択された分類リスト CATEGORIES を包含するターゲット矩形 (x0 y0 x1 y1) を返す."
  (let ((x0 1.0) (y0 1.0) (x1 0.0) (y1 0.0)
        (found nil))
    (dolist (cat categories)
      (when-let* ((rect (cdr (assoc cat moiwa-category-target-rect))))
        (setq found t
              x0    (min x0 (nth 0 rect))
              y0    (min y0 (nth 1 rect))
              x1    (max x1 (nth 2 rect))
              y1    (max y1 (nth 3 rect)))))
    (if found
        (list x0 y0 x1 y1)
      '(0.06 0.06 0.94 0.94))))

(defun moiwa--scale-strokes-to-rect (strokes rect &optional canvas-size)
  "Scale STROKES to fit in rectangle RECT while preserving aspect ratio.
RECT uses normalized coordinates inside CANVAS-SIZE (x0 y0 x1 y1)."
  (let ((bbox (moiwa--strokes-bbox strokes)))
    (when bbox
      (cl-destructuring-bind (rx0 ry0 rx1 ry1) rect
        (let* ((sz      (float (or canvas-size moiwa-canvas-size)))
               (rx0     (* sz rx0))
               (ry0     (* sz ry0))
               (rx1     (* sz rx1))
               (ry1     (* sz ry1))
               (avail-w (max (- rx1 rx0) 1.0))
               (avail-h (max (- ry1 ry0) 1.0))
               (min-x   (plist-get bbox :min-x))
               (max-x   (plist-get bbox :max-x))
               (min-y   (plist-get bbox :min-y))
               (max-y   (plist-get bbox :max-y))
               (w       (max (- max-x min-x) 1e-6))
               (h       (max (- max-y min-y) 1e-6))
               (scale   (min (/ avail-w w) (/ avail-h h)))
               (drawn-w (* w scale))
               (drawn-h (* h scale))
               (ox      (+ rx0 (/ (- avail-w drawn-w) 2.0)))
               (oy      (+ ry0 (/ (- avail-h drawn-h) 2.0))))
          (cl-loop
           for stroke in strokes
           collect (cl-loop
                    for pt in stroke
                    collect (cons (+ ox (* (- (float (car pt)) min-x) scale))
                                  (+ oy (* (- (float (cdr pt)) min-y) scale))))))))))

;;; 筆順優先・筆順無視スコアリングと認識

(defun moiwa--resolve-radical-strokes (radical)
  "RADICAL のストロークを直接ルックアップ → 抽出スペック → 範囲フォールバックの順で解決する."
  (let* ((expected (moiwa--expected-radical-strokes radical))
         (direct   (moiwa--get-perfect-strokes      radical))
         (specs    (cdr (assoc radical moiwa-radical-extraction-specs)))
         resolved)
    (cond
     ((and direct (or (null expected) (= (length direct) expected)))
      (setq resolved direct))

     (specs
      (cl-dolist (spec specs)
        (let ((cand (moiwa--extract-strokes-from-spec spec)))
          (when (and cand
                     (or (null expected) (= (length cand) expected)))
            (setq resolved cand)
            (cl-return)))))

     (direct
      (setq resolved direct)))

    resolved))

(defun moiwa--stroke-vec-distance (v1 v2)
  "リサンプリング済み2ストロークベクタ間の平均距離."
  (let ((len (min (length v1) (length v2)))
        (sum 0.0))
    (dotimes (i len)
      (setq sum (+ sum (moiwa--distance (aref v1 i) (aref v2 i)))))
    (/ sum (float (max len 1)))))

(defun moiwa--stroke-vec-centroid (v)
  "ストロークベクタ V の重心 (x . y) を返す."
  (let ((len (max (length v) 1))
        (sx 0.0)
        (sy 0.0))
    (dotimes (i len)
      (let ((pt (aref v i)))
        (setq sx (+ sx (car pt))
              sy (+ sy (cdr pt)))))
    (cons (/ sx (float len))
          (/ sy (float len)))))

(defun moiwa--score-unordered-superset (norm-input norm-dict)
  "筆順無視のスコア算出（形状距離＋ストローク位置重心の近さを貪欲対応）."
  (let ((avail (cl-loop for s across norm-dict
                        collect (cons s (moiwa--stroke-vec-centroid s))))
        (total 0.0))
    (cl-loop for in-s across norm-input
             do
             (let ((in-c (moiwa--stroke-vec-centroid in-s))
                   (best-d 1e9)
                   (best-item nil)
                   (remaining nil))
               (dolist (item avail)
                 (let* ((d-s (car item))
                        (d-c (cdr item))
                        (shape-d (moiwa--stroke-vec-distance in-s d-s))
                        (pos-d (moiwa--distance in-c d-c))
                        (d (+ shape-d (* 0.35 pos-d))))
                   (when (< d best-d)
                     (setq best-d d
                           best-item item))))
               (setq total (+ total best-d))
               (when best-item
                 (dolist (item avail)
                   (unless (eq item best-item)
                     (push item remaining)))
                 (setq avail (nreverse remaining)))))
    total))

(defun moiwa--collect-candidates-in-stroke-offsets (norm-input offsets limit)
  "NORM-INPUT に対し、OFFSETS（例: (0 1 -1)）で指定された画数差の辞書バケットから
上位 LIMIT 件の候補漢字を返す。"
  (when (> limit 0)
    (let* ((sc     (length norm-input))
           (max-sc (min moiwa-max-strokes (1- (length moiwa-dict-by-strokes))))
           (count  0)
           result)
      (catch 'enough
        (dolist (diff offsets)
          (let ((target-sc (+ sc diff)))
            (when-let* (((and (>= target-sc 1) (<= target-sc max-sc)))
                        (bucket (aref moiwa-dict-by-strokes target-sc))
                        (scored (cl-loop for (char . norm-dict) in bucket
                                         collect (cons (moiwa--score-unordered-superset
                                                        norm-input norm-dict)
                                                       char))))
              (setq scored (cl-sort scored #'< :key #'car))
              (dolist (item scored)
                (push (cdr item) result)
                (cl-incf count)
                (when (>= count limit)
                  (throw 'enough nil)))))))
      (nreverse result))))

(defun moiwa--score-ordered-with-cutoff (norm-input norm-dict cutoff)
  "NORM-INPUT と NORM-DICT を筆順一致前提で照合し、CUTOFF を超えたら早期打ち切りする。
打ち切られた場合は nil、完了した場合はスコア（float）を返す。"
  (let ((sc (length norm-input))
        (score 0.0)
        aborted)
    (if (/= sc (length norm-dict))
        nil
      (cl-loop for s below sc
               while (not aborted)
               do
               (let ((v1 (aref norm-input s))
                     (v2 (aref norm-dict s)))
                 (cl-loop for p below moiwa-resample-points
                          while (not aborted)
                          do
                          (setq score (+ score (moiwa--distance (aref v1 p) (aref v2 p))))
                          (when (> score cutoff)
                            (setq aborted t)))))
      (unless aborted
        score))))

(defun moiwa--recognize-normal-exact (norm-input limit)
  "完全一致画数（オフセット 0）で筆順優先・早期打ち切り照合を行い、上位 LIMIT 件を返す。"
  (when-let* (((> limit 0))
              (sc (length norm-input))
              ((and (> sc 0)
                    (<= sc moiwa-max-strokes)
                    (< sc (length moiwa-dict-by-strokes))))
              (bucket (aref moiwa-dict-by-strokes sc)))
    (let ((worst-top-score 1e9)
          (count 0)
          top-cands)
      (dolist (entry bucket)
        (let* ((char      (car entry))
               (norm-dict (cdr entry))
               (score     (moiwa--score-ordered-with-cutoff
                           norm-input norm-dict worst-top-score)))
          (when score
            (push (cons char score) top-cands)
            (setq top-cands (sort top-cands (lambda (a b)
                                              (< (cdr a) (cdr b)))))
            (if (< count limit)
                (cl-incf count)
              (setcdr (nthcdr (1- limit) top-cands) nil))
            (when (= count limit)
              (setq worst-top-score (cdr (nth (1- limit) top-cands)))))))
      (mapcar #'car top-cands))))

(defun moiwa--recognize-normal (strokes &optional top-n)
  "通常モード照合（完全一致画数・筆順優先を優先し、不足分は ±1 オフセットへ補完）."
  (when-let* ((strokes)
              (moiwa-dict-by-strokes)
              (limit (max 1 (or top-n moiwa-normal-candidate-limit)))
              (norm-input (moiwa--normalize-strokes strokes)))
    (let* ((collected (moiwa--recognize-normal-exact norm-input limit))
           (count (length collected)))
      (when (< count limit)
        (let* ((needed (- limit count))
               (fallback (moiwa--collect-candidates-in-stroke-offsets
                          norm-input '(1 -1) (+ needed count)))
               (rev (nreverse (copy-sequence collected))))
          (dolist (cand fallback)
            (when (and (< count limit)
                       (not (member cand rev)))
              (push cand rev)
              (cl-incf count)))
          (setq collected (nreverse rev))))
      (if (> (length collected) limit)
          (cl-subseq collected 0 limit)
        collected))))

(defun moiwa--recognize-radical (strokes &optional top-n)
  "部首モード照合：まず画数差 0 と ±1 ('(0 1 -1)) を評価し、上限に満たなければ他の画数へ拡張する。"
  (when (and strokes moiwa-dict-by-strokes)
    (let* ((limit      (max 1 (or top-n moiwa-radical-candidate-limit)))
           (norm-input (moiwa--normalize-strokes strokes))
           (sc         (length norm-input))
           (max-sc     (min moiwa-max-strokes (1- (length moiwa-dict-by-strokes))))
           (initial    (moiwa--collect-candidates-in-stroke-offsets
                        norm-input '(0 1 -1) limit))
           (seen       (make-hash-table :test 'equal))
           (count 0)
           result)

      (dolist (cand initial)
        (unless (gethash cand seen)
          (puthash cand t seen)
          (push cand result)
          (cl-incf count)))

      (when (< count limit)
        (let ((max-d (max (- max-sc sc) (1- sc)))
              (extra-offsets nil))
          (cl-loop for d from 2 to max-d
                   when (<= (+ sc d) max-sc) do (push d extra-offsets)
                   when (>= (- sc d) 1) do (push (- d) extra-offsets))
          (when extra-offsets
            (let ((more (moiwa--collect-candidates-in-stroke-offsets
                         norm-input
                         (nreverse extra-offsets)
                         (- limit count))))
              (dolist (cand more)
                (unless (gethash cand seen)
                  (puthash cand t seen)
                  (push cand result)
                  (cl-incf count)))))))

      (nreverse (cl-subseq result 0 (min count limit))))))

(defun moiwa--recognize-emoji-unordered (strokes &optional top-n)
  "絵文字モード向けに、筆順を無視して STROKES に近い候補を上位 TOP-N 件返す."
  (when-let* ((strokes)
              (moiwa-dict-by-strokes)
              (limit (max 1 (or top-n moiwa-normal-candidate-limit)))
              (norm-input (moiwa--normalize-strokes strokes)))
    (let* ((sc     (length norm-input))
           (max-sc (min moiwa-max-strokes (1- (length moiwa-dict-by-strokes))))
           (seen   (make-hash-table :test 'equal))
           (count  0)
           result)
      (dolist (cand (moiwa--collect-candidates-in-stroke-offsets
                     norm-input '(0 1 -1) limit))
        (unless (gethash cand seen)
          (puthash cand t seen)
          (push cand result)
          (cl-incf count)))
      (when (< count limit)
        (let ((max-d (max (- max-sc sc) (1- sc)))
              (extra-offsets nil))
          (cl-loop for d from 2 to max-d
                   when (<= (+ sc d) max-sc) do (push d extra-offsets)
                   when (>= (- sc d) 1) do (push (- d) extra-offsets))
          (when extra-offsets
            (dolist (cand (moiwa--collect-candidates-in-stroke-offsets
                           norm-input
                           (nreverse extra-offsets)
                           (- limit count)))
              (unless (gethash cand seen)
                (puthash cand t seen)
                (push cand result)
                (cl-incf count))))))
      (nreverse (cl-subseq result 0 (min count limit))))))

(defun moiwa--current-candidates ()
  "現在モードとストロークに応じた候補リストを返す."
  (let ((moiwa-dict-by-strokes (moiwa--active-dict-by-strokes))
        (strokes               (moiwa--active-strokes)))
    (when strokes
      (cond
       ((eq moiwa--mode-type 'radical)
        (moiwa--recognize-radical         strokes moiwa-radical-candidate-limit))

       (moiwa--use-emoji-dict
        (moiwa--recognize-emoji-unordered strokes moiwa-normal-candidate-limit))

       (t
        (moiwa--recognize-normal          strokes moiwa-normal-candidate-limit))))))

;;;; SVG 描画・スナップ・アニメーション
;;; SVG 要素生成・キャンバス描画

(defsubst moiwa--points-to-svg-attr (pts)
  (mapconcat (lambda (pt)
               (format "%.1f,%.1f" (car pt) (cdr pt)))
             pts " "))

(defun moiwa--char-to-key-string (char)
  "CHAR を辞書キー用の1文字文字列へ正規化する."
  (cond
   ((stringp char)    char)
   ((numberp char)    (char-to-string char))
   ((characterp char) (char-to-string char))
   (t                 (format "%s" char))))

(defun moiwa--get-svg-paths-for-char (char)
  "辞書 `:svg-paths` から CHAR の SVG パス文字列 (d) リストを取得する."
  (when (and char (hash-table-p moiwa--svg-paths-table))
    (gethash (moiwa--char-to-key-string char) moiwa--svg-paths-table)))

(defun moiwa--build-snapped-svg-group (d-list &optional stroke-color stroke-width)
  "KanjiVG の d 文字列リスト D-LIST を 109x109 基準で `moiwa-canvas-size` にスケーリングした SVG 要素を返す."
  (when d-list
    (let* ((sz          (float moiwa-canvas-size))
           (pad         (max 0.0 (float moiwa-canvas-padding)))
           (avail       (max 1.0 (- sz (* 2.0 pad))))
           (scale       (/ avail 109.0))
           (offset      (+ pad (/ (- avail (* 109.0 scale)) 2.0)))
           (color       (or stroke-color "#111111"))
           (desired-w   (float (or stroke-width 5.0)))
           (effective-w (/ desired-w (max 1e-4 scale)))
           (template    "<path d=\"%s\" fill=\"none\" stroke=\"%s\" stroke-width=\"%.3f\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>")
           (paths-xml   (mapconcat (lambda (d)
                                     (format template d color effective-w))
                                   d-list "")))

      (format "<g transform=\"translate(%.3f,%.3f) scale(%.6f)\">%s</g>"
              offset offset scale paths-xml))))

(defun moiwa--build-svg-data ()
  "部首ストローク（部首モード）および手書きストローク（またはスナップ SVG / 絵文字）から SVG 文字列を生成する."
  (let* ((sz          moiwa-canvas-size)
         (half        (/ sz 2))
         (radical-svg (if (eq moiwa--mode-type 'radical)
                          (mapconcat (lambda (stroke)
                                       (if (> (length stroke) 1)
                                           (format "<polyline points=\"%s\" fill=\"none\" stroke=\"#2563eb\" stroke-width=\"5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
                                                   (moiwa--points-to-svg-attr stroke))
                                         ""))
                                     moiwa--radical-strokes "")
                        ""))

         (strokes-svg (cond
                       ((and (eq moiwa--anim-mode 'svg-paths)
                             moiwa--anim-svg-paths
                             (> moiwa--anim-step 0))
                        (or (moiwa--build-anim-svg-paths-group
                             moiwa--anim-svg-paths moiwa--anim-step)
                            ""))
                       ((and (eq moiwa--anim-mode 'strokes)
                             moiwa--anim-strokes
                             (> moiwa--anim-step 0))
                        (moiwa--build-anim-strokes-svg
                         moiwa--anim-strokes moiwa--anim-step))
                       (moiwa--snapped-svg-paths
                        (or (moiwa--build-snapped-svg-group moiwa--snapped-svg-paths) ""))
                       (moiwa--snapped-emoji-char
                        (or (moiwa--build-emoji-text-svg moiwa--snapped-emoji-char) ""))
                       (t
                        (mapconcat (lambda (stroke)
                                     (if (> (length stroke) 1)
                                         (format "<polyline points=\"%s\" fill=\"none\" stroke=\"#111111\" stroke-width=\"5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
                                                 (moiwa--points-to-svg-attr stroke))
                                       ""))
                                   moiwa-strokes ""))))

         (curr-svg (if (> (length moiwa-current-stroke) 1)
                       (format "<polyline points=\"%s\" fill=\"none\" stroke=\"#4b5563\" stroke-width=\"5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"
                               (moiwa--points-to-svg-attr moiwa-current-stroke))
                     "")))
    (format "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%d\" height=\"%d\" viewBox=\"0 0 %d %d\"> \
<rect x=\"0\" y=\"0\" width=\"%d\" height=\"%d\" fill=\"#fdfdfd\" stroke=\"#333333\" stroke-width=\"2\"/> \
<line x1=\"%d\" y1=\"0\" x2=\"%d\" y2=\"%d\" stroke=\"#dddddd\" stroke-dasharray=\"4,4\"/> \
<line x1=\"0\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"#dddddd\" stroke-dasharray=\"4,4\"/> \
%s%s%s</svg>"
            sz sz sz sz sz sz half half sz half sz half
            radical-svg strokes-svg curr-svg)))

(defun moiwa--render (&optional drawing-only)
  "キャンバスと候補を描画する。"
  (let ((inhibit-read-only t)
        (svg-str (moiwa--build-svg-data)))
    (if (and moiwa--canvas-image
             (eq (car-safe moiwa--canvas-image) 'image)
             (> (buffer-size) 0))
        (progn
          (plist-put (cdr moiwa--canvas-image) :data svg-str)
          (when (fboundp 'image-flush)
            (ignore-errors (image-flush moiwa--canvas-image)))
          (force-window-update (current-buffer)))

      (erase-buffer)
      (insert (format "Moiwa [%s]\n\n"
                      (cond
                       ((eq moiwa--mode-type 'radical) "部首モード")
                       (moiwa--use-emoji-dict          "絵文字モード")
                       (t                              "通常モード"))))

      (when (eq moiwa--mode-type 'radical)
        (moiwa--insert-radical-palette))
      (setq moiwa--canvas-image (create-image svg-str 'svg t :pointer 'cross))
      (insert-image moiwa--canvas-image)
      (insert "\n\n")
      (setq moiwa--status-marker (point-marker)))

    (unless drawing-only
      (save-excursion
        (goto-char moiwa--status-marker)
        (delete-region (point) (point-max))
        (let* ((stroke-count (moiwa--display-stroke-count))
               (cands        (moiwa--current-candidates))
               (info-char    (or moiwa--snapped-char
                                 (car cands)
                                 moiwa--target-char)))
          (insert (format "画数: %d\n" stroke-count))
          (insert (format "候補: %s\n\n"
                          (if cands
                              (mapconcat (lambda (kanji)
                                           (propertize (buttonize kanji #'moiwa--select-candidate kanji)
                                                       'face 'moiwa-candidate-face))
                                         cands " ")
                            "なし")))
          (insert (moiwa--char-detail-block info-char)))
        (insert (buttonize "Q:uit"      #'moiwa-quit)              " "
                (buttonize "B:ackspace" #'moiwa-backspace)         " "
                (buttonize "C:lear"     #'moiwa-clear)             " \n")
        (insert (buttonize "A:nimate"   #'(lambda (_) 
                                            (moiwa-animate)))      " "
                (buttonize "E:moji"     #'moiwa-toggle-emoji-mode) " ")
        (unless (eq moiwa--mode-type 'radical)
          (insert (buttonize "U:ndo" #'moiwa-undo) " "))
        ))
    (redisplay t)))

(defun moiwa--build-emoji-text-svg (char &optional font-family)
  "CHAR を SVG の <text> 要素としてキャンバス中央に描画する."
  (let* ((sz     (float moiwa-canvas-size))
         (pad    (max 0.0 (float moiwa-canvas-padding)))
         (avail  (max 1.0 (- sz (* 2.0 pad))))
         (cx     (/ sz 2.0))
         (cy     (+ (/ sz 2.0) (* avail 0.18)))
         (fsize  (* avail 0.72))
         (family (or font-family moiwa-emoji-font-family))
         (ch-str (moiwa--char-to-key-string char)))
    (format "<text x=\"%.1f\" y=\"%.1f\" text-anchor=\"middle\" font-family=\"%s\" font-size=\"%.1f\" fill=\"#111111\">%s</text>"
            cx cy family fsize (xml-escape-string ch-str))))

;;; 筆順アニメーション（SVGパス／ストローク）

(defvar moiwa--anim-timer nil
  "筆順アニメーション再生用のタイマー.")

(defvar moiwa--anim-step 0
  "現在表示している画数（1始まり）.")

(defvar moiwa--anim-mode nil
  "アニメーション種別: `svg-paths' または `strokes'.")

(defvar moiwa--anim-svg-paths nil
  "アニメーション再生中の SVG パス (d) 文字列リスト.")

(defvar moiwa--anim-strokes nil
  "アニメーション再生中のストローク座標点列リスト.")

(defun moiwa-stop-animation ()
  "実行中の筆順アニメーションを停止し、アニメーション描画状態を解除する."
  (interactive)
  (when (timerp moiwa--anim-timer)
    (cancel-timer moiwa--anim-timer)
    (setq moiwa--anim-timer nil))
  (setq moiwa--anim-step 0
        moiwa--anim-mode nil
        moiwa--anim-svg-paths nil
        moiwa--anim-strokes nil))

(defun moiwa--build-anim-svg-paths-group (d-list step)
  "SVG パスリスト D-LIST のうち STEP 画目までを色分けして `<g>' 要素にする."
  (when d-list
    (let* ((sz          (float moiwa-canvas-size))
           (pad         (max 0.0 (float moiwa-canvas-padding)))
           (avail       (max 1.0 (- sz (* 2.0 pad))))
           (scale       (/ avail 109.0))
           (offset      (+ pad (/ (- avail (* 109.0 scale)) 2.0)))
           (desired-w   5.0)
           (effective-w (/ desired-w (max 1e-4 scale)))
           (idx         0)
           (paths-xml   (mapconcat (lambda (d)
                                     (cl-incf idx)
                                     (let ((color (cond
                                                   ((< idx step) "#111111")
                                                   ((= idx step) "#d93829")
                                                   (t            "#e5e7eb"))))
                                       (format "<path d=\"%s\" fill=\"none\" stroke=\"%s\" stroke-width=\"%.3f\" \
stroke-linecap=\"round\" stroke-linejoin=\"round\"/>" d color effective-w)))
                                   d-list
                                   "")))
      (format "<g transform=\"translate(%.3f,%.3f) scale(%.6f)\">%s</g>"
              offset offset scale paths-xml))))

(defun moiwa--current-animation-target ()
  "現在アニメーション対象となる文字またはストローク情報を返す.
戻り値は `(:svg-paths D-LIST)' または `(:strokes STROKES)'."
  (let* ((cands        (moiwa--current-candidates))
         (char         (or moiwa--snapped-char
                           (car cands)
                           moiwa--target-char))
         (emoji-target (or moiwa--snapped-emoji-char
                           (and moiwa--use-emoji-dict char))))
    (cond (moiwa--snapped-svg-paths
           (list :svg-paths moiwa--snapped-svg-paths))

          ((and char (moiwa--get-svg-paths-for-char char))
           (list :svg-paths (moiwa--get-svg-paths-for-char char)))

          (emoji-target
           (moiwa--ensure-emoji-dict)
           (when-let* ((e-strokes (moiwa--get-emoji-strokes emoji-target)))
             (list :strokes e-strokes)))

          (moiwa-strokes
           (list :strokes moiwa-strokes))

          (char
           (let ((p-strokes (moiwa--get-perfect-strokes char)))
             (when p-strokes
               (list :strokes p-strokes))))

          (t nil))))

(defun moiwa--build-anim-strokes-svg (strokes step)
  "ストローク点列リスト STROKES のうち STEP 画目までを色分けして SVG 要素文字列にする."
  (let ((idx 0))
    (mapconcat (lambda (stroke)
                 (cl-incf idx)
                 (if (> (length stroke) 1)
                     (let ((color (cond
                                   ((< idx step) "#111111")
                                   ((= idx step) "#d93829")
                                   (t            "#e5e7eb")))
                           (template "<polyline points=\"%s\" fill=\"none\" stroke=\"%s\" \
stroke-width=\"5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>"))
                       (format template (moiwa--points-to-svg-attr stroke) color))
                   ""))
               strokes
               "")))

(defun moiwa-animate (&optional interval)
  "現在対象となっている文字またはストロークの筆順を INTERVAL 秒ごとに再生する."
  (interactive)
  (moiwa-stop-animation)
  (let* ((target   (moiwa--current-animation-target))
         (svg-list (plist-get target :svg-paths))
         (strokes  (plist-get target :strokes))
         (total    (cond (svg-list (length svg-list))
                         (strokes  (length strokes))
                         (t        0)))
         (dt       (if (numberp interval) interval 0.5))
         (buf      (current-buffer)))
    (if (<= total 0)
        (message "アニメーション再生できるストロークがありません")
      (setq moiwa--anim-mode     (if svg-list 'svg-paths 'strokes)
            moiwa--anim-svg-paths svg-list
            moiwa--anim-strokes  strokes
            moiwa--anim-step     1)
      (moiwa--render)
      (setq moiwa--anim-timer
            (run-with-timer
             dt dt
             (lambda ()
               (if (not (buffer-live-p buf))
                   (moiwa-stop-animation)
                 (with-current-buffer buf
                   (cl-incf moiwa--anim-step)
                   (if (> moiwa--anim-step total)
                       (progn
                         (moiwa-stop-animation)
                         (moiwa--render))
                     (moiwa--render))))))))))

;;;; 入力操作・コマンド（エントリポイント）
;;; マウス入力・座標変換

(defun moiwa--event-to-canvas-xy (pos)
  "マウスイベントのposから、キャンバス論理座標 (0..moiwa-canvas-size) へ変換する"
  (when-let* ((xy        (posn-object-x-y pos))
              (img       (posn-image pos))
              ((eq (car-safe img) 'image))
              (disp-size (image-size img t))
              (disp-w    (float (car disp-size)))
              (disp-h    (float (cdr disp-size))))
    (cons (* (car xy) (/ (float moiwa-canvas-size) disp-w))
          (* (cdr xy) (/ (float moiwa-canvas-size) disp-h)))))

(defun moiwa--clamp-canvas-xy (x y)
  "座標 (X . Y) を [0, `moiwa-canvas-size'] の範囲に収める."
  (let ((max-xy (float moiwa-canvas-size)))
    (cons (max 0.0 (min max-xy (float x)))
          (max 0.0 (min max-xy (float y))))))

(defun moiwa-mouse-down (event)
  "マウスドラッグでキャンバス上にストロークを描画する."
  (interactive "e")
  (let* ((pos       (event-start event))
         (xy        (moiwa--event-to-canvas-xy pos))
         (img       (posn-image pos))
         (disp-size (when (and (consp img) (eq (car img) 'image))
                      (image-size img t)))
         (canvas-f  (float moiwa-canvas-size))
         (scale-x   (/ canvas-f
                       (if disp-size (max 1.0 (float (car disp-size))) canvas-f)))
         (scale-y   (/ canvas-f
                       (if disp-size (max 1.0 (float (cdr disp-size))) canvas-f))))
    (when xy
      (setq moiwa--snapped-svg-paths  nil
            moiwa--snapped-emoji-char nil
            moiwa--snapped-char       nil
            moiwa-current-stroke      (list (moiwa--clamp-canvas-xy (car xy) (cdr xy))))
      (moiwa--render t)
      (track-mouse
        (let ((ev (read-event)))
          (while (mouse-movement-p ev)
            (let* ((mpos (event-start ev))
                   (mxy  (posn-object-x-y mpos)))
              (when mxy
                (let ((pt (moiwa--clamp-canvas-xy (* (car mxy) scale-x)
                                                   (* (cdr mxy) scale-y))))
                  (unless (equal pt (car moiwa-current-stroke))
                    (push pt moiwa-current-stroke)
                    (moiwa--render t)))))
            (setq ev (read-event)))))
      (when (> (length moiwa-current-stroke) 1)
        (setq moiwa-strokes (append moiwa-strokes (list (nreverse moiwa-current-stroke)))))
      (setq moiwa-current-stroke nil)
      (moiwa--render nil))))

;;; 編集・モード切替・終了コマンド

(defun moiwa-clear (&optional _)
  (interactive)
  (setq moiwa--radical-strokes    nil
        moiwa--selected-radicals  nil
        moiwa-strokes             nil
        moiwa-current-stroke      nil
        moiwa--snapped-svg-paths  nil
        moiwa--snapped-emoji-char nil
        moiwa--snapped-char       nil
        moiwa--canvas-image       nil)
  (moiwa--render))

(defun moiwa-undo (&optional _)
  (interactive)
  (unless (eq moiwa--mode-type 'radical)
    (setq moiwa-strokes (butlast moiwa-strokes))
    (moiwa--render)))

(defun moiwa-backspace (&optional _)
  (interactive)
  (when (window-live-p moiwa--target-window)
    (with-selected-window moiwa--target-window
      (delete-char -1))))

(defun moiwa-quit (&optional _)
  "Moiwaの子フレームを閉じる"
  (interactive)
  (when (fboundp 'moiwa-stop-animation)
    (moiwa-stop-animation))
  (when (and moiwa--frame
             (frame-live-p moiwa--frame))
    (let ((frame moiwa--frame))
      (setq moiwa--frame nil)
      (delete-frame frame))
    (when-let* ((buf (get-buffer " *Moiwa*")))
      (kill-buffer buf))))

(defun moiwa-toggle-emoji-mode ()
  "Moiwa バッファ内で絵文字モードを切り替える."
  (interactive)
  (let ((buf (if (string= (buffer-name) " *Moiwa*")
                 (current-buffer)
               (get-buffer " *Moiwa*"))))
    (if (not (buffer-live-p buf))
        (message "Moiwa: *Moiwa* バッファが見つかりません")
      (with-current-buffer buf
        (setq moiwa--use-emoji-dict (not moiwa--use-emoji-dict))
        (when moiwa--use-emoji-dict
          (moiwa--ensure-emoji-dict))
        (if (and moiwa--use-emoji-dict (null moiwa-dict-emoji))
            (progn
              (setq moiwa--use-emoji-dict nil)
              (message "Moiwa: 絵文字辞書が見つかりません (%s)" moiwa-emoji-dict-file))
          (message "Moiwa: %s" (if moiwa--use-emoji-dict "絵文字モード" "通常モード"))
          (setq moiwa--canvas-image nil)
          (let ((moiwa-dict-by-strokes (moiwa--active-dict-by-strokes)))
            (moiwa--render)))))))

(defun moiwa--emoji-char-p (char)
  "CHAR が絵文字（または絵文字辞書収録文字）なら非 nil を返す."
  (when char
    (let* ((code (if (characterp char)
                     char
                   (string-to-char (moiwa--char-to-key-string char))))
           (in-block (or (and (>= code #x2600) (<= code #x27BF))
                         (and (>= code #x1F300) (<= code #x1FAFF)))))
      (or in-block
          (and (moiwa--ensure-emoji-dict)
               (moiwa--get-emoji-strokes code))))))

;;; エントリポイント（M-x moiwa）

;;;###autoload
(defun moiwa (&optional arg)
  "手書き漢字入力を開く。
ARG が nil（プレフィックスなし）なら通常モード、非 nil（C-u）なら部首モードで起動する。"
  (interactive "P")
  (unless moiwa--dict-loaded
    (moiwa-load-dict))

  (setq moiwa--mode-type     (if arg 'radical 'normal)
        moiwa--target-window (selected-window))

  (let* ((initial-char    (when (eq moiwa--mode-type 'normal)
                            (moiwa--char-at-point)))
         (svg-d-list      (and initial-char
                               moiwa-snap-to-kanjivg
                               (moiwa--get-svg-paths-for-char initial-char)))
         (perfect-strokes (and initial-char
                               (not svg-d-list)
                               (moiwa--get-perfect-strokes initial-char)))
         (emoji-p        (and initial-char
                              moiwa-snap-to-kanjivg
                              (not svg-d-list)
                              (not perfect-strokes)
                              (moiwa--emoji-char-p initial-char))))

    (when (and moiwa--frame
               (frame-live-p moiwa--frame))
      (delete-frame moiwa--frame))

    (let* ((parent       (selected-frame))
           (frame        (moiwa--create-child-frame parent))
           (buf          (moiwa--setup-buffer))
           (line-h       (frame-char-height frame))
           (extra-lines  (moiwa--effective-extra-lines))
           (f-width      (+ moiwa-canvas-size moiwa-frame-extra-width))
           (raw-height   (+ moiwa-canvas-size
                            (* line-h extra-lines)
                            moiwa-frame-extra-height))
           (max-h        (max 200 (- (display-pixel-height) 64)))
           (f-height     (min raw-height max-h)))
      (setq moiwa--frame frame)

      (setq moiwa--target-char       initial-char
            moiwa--radical-strokes   nil
            moiwa--selected-radicals nil
            moiwa-current-stroke     nil
            moiwa--canvas-image      nil)

      (cond (svg-d-list
             (setq moiwa-strokes            nil
                   moiwa--snapped-svg-paths svg-d-list
                   moiwa--snapped-char      initial-char))

            (perfect-strokes
             (setq moiwa-strokes            perfect-strokes
                   moiwa--snapped-svg-paths nil
                   moiwa--snapped-char      initial-char))

            (emoji-p
             (setq moiwa-strokes             nil
                   moiwa--snapped-svg-paths  nil
                   moiwa--snapped-emoji-char (moiwa--char-to-key-string initial-char)
                   moiwa--snapped-char       initial-char))

            (t
             (setq moiwa-strokes            nil
                   moiwa--snapped-svg-paths nil
                   moiwa--snapped-char      nil)))

      (let ((win (frame-root-window frame)))
        (set-window-buffer win buf)
        (with-current-buffer buf
          (moiwa--render))
        (set-frame-size frame f-width f-height t)
        (let* ((edges (frame-position parent))
               (px    (if (consp edges) (car edges) 0))
               (py    (if (consp edges) (cdr edges) 0))
               (left  (+ px (/ (- (frame-pixel-width parent) f-width) 2)))
               (top   (max 0 (+ py (/ (- (frame-pixel-height parent) f-height) 2)))))
          (set-frame-position frame left top))
        (make-frame-visible frame)
        (select-frame-set-input-focus frame)
        (set-window-start win 1)))))

(provide 'moiwa)
;;; moiwa.el ends here
