;;; moiwa-builder.el --- KanjiVG Dictionary Builder for Moiwa -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; Version: 0.2
;; Author: Tsuyoshi Kitamoto <tsuyoshi.kitamoto@gmail.com>
;; Package-Requires: ((emacs "30.1") (cl-lib "0.5") (xml))
;; License:
;;   - This Emacs Lisp program is licensed under the GNU GPL-3.0-or-later.
;;   - The source KanjiVG data and the generated `moiwa-dict.eld`
;;     are licensed under the Creative Commons Attribution-ShareAlike 3.0 License (CC BY-SA 3.0).

;;; Commentary:
;; 1) KanjiVGの入手:
;;    - GitHub から KanjiVG の main.zip を用意します。
;;
;; 2) 辞書のビルド:
;;    - Emacsでコードを読み込んだ後、M-x moiwa-build-dict を実行し、KanjiVG の SVG フォルダを指定します。
;;    - 全 SVG がパースされ、`moiwa-dict-file` にロード可能な形で保存されます。

(require 'xml)
(require 'cl-lib)
(require 'subr-x)
(require 'moiwa) ; moiwa--normalize-strokes, moiwa-dict-file 等を参照

(defun moiwa--clean-svg-d (d)
  "KanjiVGのSVGパス文字列 D の改行や余分な空白を整理する"
  (string-trim (replace-regexp-in-string "[ \t\r\n]+" " " d)))

(defun moiwa--parse-svg-path (d)
  "KanjiVGのSVGパス文字列 d から、絶対座標の点列 ((x . y) ...) を抽出する"
  (let ((tokens nil)
        (pos 0)
        (pts nil)
        (cx 0.0) (cy 0.0)
        (cmd nil))
    (while (string-match "\\([MmCcSsLlHhVvZz]\\|[-+]?[0-9]*\\.?[0-9]+\\)" d pos)
      (push (match-string 1 d) tokens)
      (setq pos (match-end 0)))
    (setq tokens (nreverse tokens))
    (while tokens
      (let ((tok (car tokens)))
        (if (string-match-p "^[A-Za-z]$" tok)
            (progn
              (setq cmd tok)
              (setq tokens (cdr tokens)))
          (when (string= cmd "M") (setq cmd "L"))
          (when (string= cmd "m") (setq cmd "l"))
          (cond
           ((string= cmd "M")
            (setq cx (string-to-number (nth 0 tokens))
                  cy (string-to-number (nth 1 tokens)))
            (push (cons cx cy) pts)
            (setq tokens (nthcdr 2 tokens)))
           ((string= cmd "m")
            (setq cx (+ cx (string-to-number (nth 0 tokens)))
                  cy (+ cy (string-to-number (nth 1 tokens))))
            (push (cons cx cy) pts)
            (setq tokens (nthcdr 2 tokens)))
           ((string= cmd "C")
            (setq cx (string-to-number (nth 4 tokens))
                  cy (string-to-number (nth 5 tokens)))
            (push (cons cx cy) pts)
            (setq tokens (nthcdr 6 tokens)))
           ((string= cmd "c")
            (setq cx (+ cx (string-to-number (nth 4 tokens)))
                  cy (+ cy (string-to-number (nth 5 tokens))))
            (push (cons cx cy) pts)
            (setq tokens (nthcdr 6 tokens)))
           ((string= cmd "S")
            (setq cx (string-to-number (nth 2 tokens))
                  cy (string-to-number (nth 3 tokens)))
            (push (cons cx cy) pts)
            (setq tokens (nthcdr 4 tokens)))
           ((string= cmd "s")
            (setq cx (+ cx (string-to-number (nth 2 tokens)))
                  cy (+ cy (string-to-number (nth 3 tokens))))
            (push (cons cx cy) pts)
            (setq tokens (nthcdr 4 tokens)))
           ((string= cmd "L")
            (setq cx (string-to-number (nth 0 tokens))
                  cy (string-to-number (nth 1 tokens)))
            (push (cons cx cy) pts)
            (setq tokens (nthcdr 2 tokens)))
           ((string= cmd "l")
            (setq cx (+ cx (string-to-number (nth 0 tokens)))
                  cy (+ cy (string-to-number (nth 1 tokens))))
            (push (cons cx cy) pts)
            (setq tokens (nthcdr 2 tokens)))
           (t
            (setq tokens (cdr tokens)))))))
    (nreverse pts)))

(defun moiwa--extract-xml-paths (nodes)
  "XMLノード（またはxml-parse-fileが返すノードのリスト）からストロークのpath要素を探す"
  (let ((paths nil)
        (node-list (if (and (consp nodes) (symbolp (car nodes)))
                       (list nodes)
                     nodes)))
    (dolist (node node-list)
      (when (consp node)
        (let ((tag (xml-node-name node))
              (attr (xml-node-attributes node)))
          (cond
           ((eq tag 'path)
            (let ((d (cdr (assq 'd attr)))
                  (id (cdr (assq 'id attr))))
              (when (and d (or (not id) (string-match-p "-s[0-9]+" id)))
                (let ((pts (moiwa--parse-svg-path d)))
                  (when (> (length pts) 1)
                    (setq paths (append paths (list pts))))))))
           (t
            (let ((child-paths (moiwa--extract-xml-paths (xml-node-children node))))
              (when child-paths
                (setq paths (append paths child-paths)))))))))
    paths))

(defun moiwa--extract-xml-path-strings (nodes)
  "XMLノード（またはxml-parse-fileが返すノードのリスト）からストロークのSVGパス文字列(d)を抽出する"
  (let ((d-list nil)
        (node-list (if (and (consp nodes) (symbolp (car nodes)))
                       (list nodes)
                     nodes)))
    (dolist (node node-list)
      (when (consp node)
        (let ((tag (xml-node-name node))
              (attr (xml-node-attributes node)))
          (cond
           ((eq tag 'path)
            (let ((d (cdr (assq 'd attr)))
                  (id (cdr (assq 'id attr))))
              (when (and d (or (not id) (string-match-p "-s[0-9]+" id)))
                (let ((pts (moiwa--parse-svg-path d))
                      (cleaned (moiwa--clean-svg-d d)))
                  (when (and (> (length pts) 1)
                             (not (string-empty-p cleaned)))
                    (setq d-list (append d-list (list cleaned))))))))
           (t
            (let ((child-d (moiwa--extract-xml-path-strings (xml-node-children node))))
              (when child-d
                (setq d-list (append d-list child-d)))))))))
    d-list))

;;;###autoload
(defun moiwa-build-dict (kanjivg-dir)
  "KanjiVGのSVG群をパースし、事前正規化・画数インデックス済みのベクタと
   スナップ描画用SVGパス群を `moiwa-dict-file' へ永続化する"
  (interactive "DKanjiVG svg directory: ")
  (message "KanjiVGのパースおよび事前正規化を開始します...")
  (let* ((svg-files (directory-files kanjivg-dir t "\\.svg$"))
         (total (max (length svg-files) 6700))
         (dict-vec (make-vector (1+ moiwa-max-strokes) nil))
         (paths-hash (make-hash-table :test 'equal))
         (seen (make-hash-table :test 'equal))
         (processed 0)
         (count 0)
         (start-time (current-time)))
    (dolist (file svg-files)
      (setq processed (1+ processed))
      (when (or (= (mod processed 100) 0)
                (= processed (length svg-files)))
        (let ((percent (min 100.0 (* (/ (float processed) total) 100.0))))
          (message "KanjiVGビルド中... %5.1f%% (%d / %d)"
                   percent processed total)))
      (let* ((filename (file-name-nondirectory file))
             (hex-str (file-name-sans-extension filename))
             (char (ignore-errors
                     (when (string-match-p "^[0-9a-fA-F]+" hex-str)
                       (char-to-string (string-to-number hex-str 16))))))
        (when (and char (> (length char) 0) (not (gethash char seen)))
          (let* ((xml-data (xml-parse-file file))
                 (raw-paths (moiwa--extract-xml-paths xml-data))
                 (raw-d-list (moiwa--extract-xml-path-strings xml-data))
                 (sc (length raw-paths)))
            (when (and (> sc 0) (<= sc moiwa-max-strokes))
              ;; ビルド時点でリサンプリング＋正規化済みベクタへ変換
              (let ((norm-vec (moiwa--normalize-strokes raw-paths)))
                (puthash char t seen)
                (push (cons char norm-vec) (aref dict-vec sc))
                (when raw-d-list
                  (puthash char raw-d-list paths-hash))
                (setq count (1+ count))))))))
    ;; 各画数バケットの順序を正順に整える
    (dotimes (i (length dict-vec))
      (aset dict-vec i (nreverse (aref dict-vec i))))
    (message "事前正規化済みベクタおよびSVGパス群をシリアライズ中...")
    (let ((coding-system-for-write 'utf-8-unix))
      (with-temp-file moiwa-dict-file
        (let ((print-level nil)
              (print-length nil)
              (print-circle nil))
          ;; ライセンス表記のコメントをファイルの先頭に挿入
          (insert ";;; moiwa-dict.eld --- Pre-normalized KanjiVG dictionary for Moiwa\n")
          (insert ";;\n")
          (insert ";; This dictionary is derived from KanjiVG (Original work by Ulrich Apel).\n")
          (insert ";; Website: http://kanjivg.tagaini.net\n")
          (insert ";; This work is distributed under the conditions of the Creative Commons\n")
          (insert ";; Attribution-Share Alike 3.0 Licence.\n")
          (insert ";; See http://creativecommons.org/licenses/by-sa/3.0/ for more details.\n")
          (insert ";;; --------------------------------------------------------------------------\n\n")
          ;; データ本体を書き出す
          (prin1 (list :version 3
                       :resample-points moiwa-resample-points
                       :max-strokes moiwa-max-strokes
                       :data dict-vec
                       :svg-paths paths-hash)
                 (current-buffer))))
      (message "KanjiVGビルド完了: %d 文字を事前正規化済み形式で %s に保存しました (%.2f秒)"
               count moiwa-dict-file
               (float-time (time-subtract (current-time) start-time))))))

(provide 'moiwa-builder)
