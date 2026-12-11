;;; moiwa-build-kanjidic2.el --- KANJIDIC2 On/Kun Readings Builder for Moiwa -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; Author: Tsuyoshi Kitamoto <tsuyoshi.kitamoto@gmail.com>
;; Package-Requires: ((emacs "30.1") (cl-lib "0.5") (xml))
;; License: GPL-3.0-or-later

;;; Commentary:
;; Extract Japanese on-yomi (`ja_on`) and kun-yomi (`ja_kun`) readings from
;; KANJIDIC2 XML and write them to `moiwa-readings-file'.

(require 'xml)
(require 'cl-lib)
(require 'subr-x)

(defcustom moiwa-readings-file
  (expand-file-name "moiwa-dict-readings.eld" user-emacs-directory)
  "KANJIDIC2 から抽出した音読み・訓読みデータの保存先ファイル."
  :type 'file
  :group 'moiwa)

(defun moiwa--extract-on-kun-from-character (char-node)
  "KANJIDIC2 の <character> ノードから (文字 :on (...) :kun (...)) を返す."
  (let ((literal (car (xml-node-children (car (xml-get-children char-node 'literal)))))
        (on-list nil)
        (kun-list nil))
    (when (and (stringp literal) (not (string-empty-p literal)))
      (dolist (rm (xml-get-children char-node 'reading_meaning))
        (dolist (rmg (xml-get-children rm 'rmgroup))
          (dolist (rd (xml-get-children rmg 'reading))
            (let ((r-type (cdr (assq 'r_type (xml-node-attributes rd))))
                  (text (car (xml-node-children rd))))
              (when (and (stringp text) (not (string-empty-p text)))
                (cond
                 ((string= r-type "ja_on")
                  (unless (member text on-list)
                    (push text on-list)))
                 ((string= r-type "ja_kun")
                  (unless (member text kun-list)
                    (push text kun-list)))))))))
      (when (or on-list kun-list)
        (list literal
              :on (nreverse on-list)
              :kun (nreverse kun-list))))))

;;;###autoload
(defun moiwa-build-kanjidic2 (kanjidic2-file &optional out-file)
  "KANJIDIC2-FILE から音読み（ja_on）と訓読み（ja_kun）のみを抽出し、
OUT-FILE（既定は `moiwa-readings-file'）へ保存する."
  (interactive
   (list (read-file-name "KANJIDIC2 XML file: " nil nil t)
         (read-file-name "Output readings file: "
                        (file-name-directory (expand-file-name moiwa-readings-file))
                        nil nil
                        (file-name-nondirectory moiwa-readings-file))))
  (let ((target-file (or out-file moiwa-readings-file))
        (start-time (current-time))
        (entries nil)
        (seen (make-hash-table :test 'equal)))
    (message "KANJIDIC2 から音読み・訓読みを抽出中...")
    (let ((xml-tree
           (with-temp-buffer
             (let ((coding-system-for-read 'utf-8))
               (insert-file-contents kanjidic2-file))
             (if (fboundp 'libxml-parse-xml-region)
                 (libxml-parse-xml-region (point-min) (point-max))
               (xml-parse-region (point-min) (point-max))))))
      (dolist (char-node (xml-get-children xml-tree 'character))
        (let ((entry (moiwa--extract-on-kun-from-character char-node)))
          (when (and entry (not (gethash (car entry) seen)))
            (puthash (car entry) t seen)
            (push entry entries)))))
    (setq entries (nreverse entries))
    (make-directory (file-name-directory (expand-file-name target-file)) t)
    (let ((coding-system-for-write 'utf-8-unix))
      (with-temp-file target-file
        (let ((print-level  nil)
              (print-length nil)
              (print-circle nil))
          (insert ";;; moiwa-dict-readings.eld --- On/Kun readings dictionary for Moiwa\n")
          (insert ";;\n")
          (insert ";; This dictionary is derived from KANJIDIC2 (Electronic Dictionary\n")
          (insert ";; Research and Development Group - EDRDG).\n")
          (insert ";; Website: https://www.edrdg.org/kanjidic/kanjd2index_legacy.html\n")
          (insert ";; Licence: https://www.edrdg.org/edrdg/licence.html\n")
          (insert ";;\n")
          (insert ";; This work is distributed under the conditions of the Creative Commons\n")
          (insert ";; Attribution-ShareAlike 4.0 International (CC BY-SA 4.0) Licence.\n")
          (insert ";; See https://creativecommons.org/licenses/by-sa/4.0/ for more details.\n")
          (insert ";;; --------------------------------------------------------------------------\n\n")
          (insert ";;\n")
          (prin1 entries (current-buffer)))))
    (message "KANJIDIC2 ビルド完了: %d 文字の音訓データを %s に保存しました (%.2f秒)"
             (length entries)
             target-file
             (float-time (time-subtract (current-time) start-time)))))

(provide 'moiwa-build-kanjidic2)
;;; moiwa-build-kanjidic2.el ends here
