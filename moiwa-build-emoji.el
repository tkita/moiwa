;;; moiwa-build-emoji.el --- All-in-one in-memory emoji ELD builder -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; Version: 0.1
;; Author: Tsuyoshi Kitamoto <tsuyoshi.kitamoto@gmail.com>
;; Package-Requires: ((emacs "30.1") (cl-lib "0.5"))
;; License:
;;   - This Emacs Lisp program is licensed under the GNU GPL-3.0-or-later.

;;; Commentary:
;;;  NotoEmoji-Regular.ttf は、利用者各位が Google Fonts からダウンロードしてください。
;;;   https://fonts.google.com/noto/specimen/Noto+Emoji (2026.11 時点で 886,572 byte)

(require 'cl-lib)

(defgroup moiwa-emoji-eld nil
  "TTF からオンメモリ一気通貫で絵文字辞書を生成する."
  :group 'moiwa)

(defcustom moiwa-emoji-resample-points 24
  "1 輪郭あたりのリサンプリング点数."
  :type 'integer
  :group 'moiwa-emoji)

(defcustom moiwa-emoji-max-strokes 32
  "最大画数バケット."
  :type 'integer
  :group 'moiwa-emoji)

(defcustom moiwa-emoji-min-contour-points 3
  "有効な輪郭として採用する最小頂点数."
  :type 'integer
  :group 'moiwa-emoji)

(defconst moiwa-emoji--on-curve        #x01)
(defconst moiwa-emoji--x-short         #x02)
(defconst moiwa-emoji--y-short         #x04)
(defconst moiwa-emoji--repeat          #x08)
(defconst moiwa-emoji--x-same-or-pos   #x10)
(defconst moiwa-emoji--y-same-or-neg   #x20)

(defconst moiwa-emoji--arg-1-and-2-are-words #x0001)
(defconst moiwa-emoji--args-are-xy-values    #x0002)
(defconst moiwa-emoji--we-have-a-scale       #x0008)
(defconst moiwa-emoji--more-components       #x0020)
(defconst moiwa-emoji--we-have-an-x-and-y    #x0040)
(defconst moiwa-emoji--we-have-a-2x2         #x0080)

;;; SFNT / TTF バイナリ読み取り

(defun moiwa-emoji--u8 (buf pos)
  (aref buf pos))

(defun moiwa-emoji--u16 (buf pos)
  (+ (ash (aref buf pos) 8)
     (aref buf (1+ pos))))

(defun moiwa-emoji--s16 (buf pos)
  (let ((v (moiwa-emoji--u16 buf pos)))
    (if (>= v #x8000) (- v #x10000) v)))

(defun moiwa-emoji--u32 (buf pos)
  (+ (ash (aref buf pos) 24)
     (ash (aref buf (+ pos 1)) 16)
     (ash (aref buf (+ pos 2)) 8)
     (aref buf (+ pos 3))))

(defun moiwa-emoji--tag (buf pos)
  (mapconcat #'char-to-string
             (list (aref buf pos)
                   (aref buf (+ pos 1))
                   (aref buf (+ pos 2))
                   (aref buf (+ pos 3)))
             ""))

(defun moiwa-emoji--read-bytes (file)
  (let ((coding-system-for-read 'binary))
    (with-temp-buffer
      (set-buffer-multibyte nil)
      (insert-file-contents-literally file)
      (vconcat (string-to-unibyte (buffer-string))))))

(defun moiwa-emoji--table-dir (buf)
  (let* ((num-tables (moiwa-emoji--u16 buf 4))
         (tables (make-hash-table :test 'equal :size (max 32 (* 2 num-tables)))))
    (dotimes (i num-tables)
      (let* ((p (+ 12 (* i 16)))
             (tag (moiwa-emoji--tag buf p))
             (off (moiwa-emoji--u32 buf (+ p 8)))
             (len (moiwa-emoji--u32 buf (+ p 12))))
        (puthash tag (list :offset off :length len) tables)))
    tables))

(defun moiwa-emoji--loc-format (buf tables)
  (let ((off (plist-get (gethash "head" tables) :offset)))
    (unless off (error "SFNT に head テーブルがありません"))
    (moiwa-emoji--s16 buf (+ off 50))))

(defun moiwa-emoji--num-glyphs (buf tables)
  (let ((off (plist-get (gethash "maxp" tables) :offset)))
    (unless off (error "SFNT に maxp テーブルがありません"))
    (moiwa-emoji--u16 buf (+ off 4))))

(defun moiwa-emoji--locs (buf tables num-glyphs loc-fmt)
  (let* ((off (plist-get (gethash "loca" tables) :offset))
         (count (1+ num-glyphs))
         (locs (make-vector count 0)))
    (unless off (error "SFNT に loca テーブルがありません"))
    (if (= loc-fmt 0)
        (dotimes (i count)
          (aset locs i (* 2 (moiwa-emoji--u16 buf (+ off (* i 2))))))
      (dotimes (i count)
        (aset locs i (moiwa-emoji--u32 buf (+ off (* i 4))))))
    locs))

(defun moiwa-emoji--cmap (buf tables)
  (let* ((base (plist-get (gethash "cmap" tables) :offset))
         (num-sub (moiwa-emoji--u16 buf (+ base 2)))
         (best-off nil)
         (best-prio -1)
         pairs)
    (unless base (error "SFNT に cmap テーブルがありません"))
    (dotimes (i num-sub)
      (let* ((rec (+ base 4 (* i 8)))
             (plat (moiwa-emoji--u16 buf rec))
             (enc (moiwa-emoji--u16 buf (+ rec 2)))
             (sub (+ base (moiwa-emoji--u32 buf (+ rec 4))))
             (fmt (moiwa-emoji--u16 buf sub))
             (prio (cond
                    ((and (= plat 3) (= enc 10) (= fmt 12)) 4)
                    ((and (= plat 0) (= fmt 12)) 3)
                    ((and (= plat 3) (= enc 1) (= fmt 4)) 2)
                    ((and (= plat 0) (= fmt 4)) 1)
                    (t -1))))
        (when (> prio best-prio)
          (setq best-prio prio
                best-off sub))))
    (when best-off
      (let ((fmt (moiwa-emoji--u16 buf best-off)))
        (cond
         ((= fmt 4)
          (let* ((seg-count (/ (moiwa-emoji--u16 buf (+ best-off 6)) 2))
                 (end-base (+ best-off 14))
                 (start-base (+ end-base (* 2 seg-count) 2))
                 (delta-base (+ start-base (* 2 seg-count)))
                 (range-base (+ delta-base (* 2 seg-count))))
            (dotimes (i seg-count)
              (let ((end-c (moiwa-emoji--u16 buf (+ end-base (* i 2))))
                    (start-c (moiwa-emoji--u16 buf (+ start-base (* i 2))))
                    (delta (moiwa-emoji--s16 buf (+ delta-base (* i 2))))
                    (range-pos (+ range-base (* i 2)))
                    (range-off (moiwa-emoji--u16 buf (+ range-base (* i 2)))))
                (unless (= start-c #xFFFF)
                  (cl-loop for cp from start-c to end-c do
                           (let ((gid (if (= range-off 0)
                                          (logand (+ cp delta) #xFFFF)
                                        (let* ((addr (+ range-pos range-off (* 2 (- cp start-c))))
                                               (raw (moiwa-emoji--u16 buf addr)))
                                          (if (= raw 0) 0 (logand (+ raw delta) #xFFFF))))))
                             (when (> gid 0)
                               (push (cons cp gid) pairs)))))))))
         ((= fmt 12)
          (let ((n-groups (moiwa-emoji--u32 buf (+ best-off 12))))
            (dotimes (g n-groups)
              (let* ((gp (+ best-off 16 (* g 12)))
                     (start-c (moiwa-emoji--u32 buf gp))
                     (end-c (moiwa-emoji--u32 buf (+ gp 4)))
                     (start-gid (moiwa-emoji--u32 buf (+ gp 8))))
                (cl-loop for cp from start-c to end-c
                         for gid = (+ start-gid (- cp start-c))
                         do (when (> gid 0)
                              (push (cons cp gid) pairs))))))))))
    (nreverse pairs)))

;;; glyf 輪郭抽出

(defun moiwa-emoji--transform (contours a b c d tx ty)
  (cl-loop for contour in contours
           collect
           (cl-loop for (x y on) in contour
                    collect (list (round (+ (* a x) (* c y) tx))
                                  (round (+ (* b x) (* d y) ty))
                                  on))))

(defun moiwa-emoji--simple-glyf (buf start num-contours)
  (let ((pos (+ start 10))
        (end-pts (make-vector num-contours 0)))
    (dotimes (i num-contours)
      (aset end-pts i (moiwa-emoji--u16 buf pos))
      (setq pos (+ pos 2)))
    (let* ((num-pts (if (> num-contours 0)
                        (1+ (aref end-pts (1- num-contours)))
                      0))
           (instr-len (moiwa-emoji--u16 buf pos)))
      (setq pos (+ pos 2 instr-len))
      (when (> num-pts 0)
        (let ((flags (make-vector num-pts 0))
              (xs (make-vector num-pts 0))
              (ys (make-vector num-pts 0))
              (idx 0))
          (while (< idx num-pts)
            (let ((fl (moiwa-emoji--u8 buf pos)))
              (setq pos (1+ pos))
              (aset flags idx fl)
              (setq idx (1+ idx))
              (when (/= (logand fl moiwa-emoji--repeat) 0)
                (let ((rep (moiwa-emoji--u8 buf pos)))
                  (setq pos (1+ pos))
                  (dotimes (_ rep)
                    (when (< idx num-pts)
                      (aset flags idx fl)
                      (setq idx (1+ idx))))))))
          (let ((cx 0))
            (dotimes (i num-pts)
              (let ((fl (aref flags i)))
                (cond ((/= (logand fl moiwa-emoji--x-short) 0)
                       (let ((dx (moiwa-emoji--u8 buf pos)))
                         (setq pos (1+ pos)
                               cx (+ cx (if (/= (logand fl moiwa-emoji--x-same-or-pos) 0)
                                            dx
                                          (- dx))))))
                      ((/= (logand fl moiwa-emoji--x-same-or-pos) 0) nil)
                      (t (setq cx (+ cx (moiwa-emoji--s16 buf pos))
                               pos (+ pos 2)))))
              (aset xs i cx)))
          (let ((cy 0))
            (dotimes (i num-pts)
              (let ((fl (aref flags i)))
                (cond ((/= (logand fl moiwa-emoji--y-short) 0)
                       (let ((dy (moiwa-emoji--u8 buf pos)))
                         (setq pos (1+ pos)
                               cy (+ cy (if (/= (logand fl moiwa-emoji--y-same-or-neg) 0)
                                            dy
                                          (- dy))))))
                      ((/= (logand fl moiwa-emoji--y-same-or-neg) 0) nil)
                      (t (setq cy (+ cy (moiwa-emoji--s16 buf pos))
                               pos (+ pos 2)))))
              (aset ys i cy)))
          (let ((pt-start 0) contours)
            (dotimes (c num-contours)
              (let ((pt-end (aref end-pts c)) pts)
                (cl-loop for p from pt-start to pt-end do
                         (push (list (aref xs p)
                                     (aref ys p)
                                     (if (/= (logand (aref flags p) moiwa-emoji--on-curve) 0) 1 0))
                               pts))
                (push (nreverse pts) contours)
                (setq pt-start (1+ pt-end))))
            (nreverse contours)))))))

(defun moiwa-emoji--glyf-contours (buf glyf-off locs gid &optional depth)
  (let* ((d (or depth 0))
         (start (+ glyf-off (aref locs gid)))
         (end (+ glyf-off (aref locs (1+ gid)))))
    (when (and (< d 8) (> end start))
      (let ((nc (moiwa-emoji--s16 buf start)))
        (cond
         ((> nc 0)
          (moiwa-emoji--simple-glyf buf start nc))
         ((< nc 0)
          (let ((pos (+ start 10)) (more t) all)
            (while (and more (< pos end))
              (let* ((flags (moiwa-emoji--u16 buf pos))
                     (comp-gid (moiwa-emoji--u16 buf (+ pos 2)))
                     (arg1 0) (arg2 0))
                (setq pos (+ pos 4))
                (if (/= (logand flags moiwa-emoji--arg-1-and-2-are-words) 0)
                    (setq arg1 (moiwa-emoji--s16 buf pos)
                          arg2 (moiwa-emoji--s16 buf (+ pos 2))
                          pos (+ pos 4))
                  (setq arg1 (if (/= (logand flags moiwa-emoji--args-are-xy-values) 0)
                                 (let ((v (moiwa-emoji--u8 buf pos)))
                                   (if (>= v #x80) (- v #x100) v))
                               (moiwa-emoji--u8 buf pos))
                        arg2 (if (/= (logand flags moiwa-emoji--args-are-xy-values) 0)
                                 (let ((v (moiwa-emoji--u8 buf (1+ pos))))
                                   (if (>= v #x80) (- v #x100) v))
                               (moiwa-emoji--u8 buf (1+ pos)))
                        pos (+ pos 2)))
                (let ((a 1.0) (b 0.0) (c 0.0) (d-mat 1.0)
                      (tx (if (/= (logand flags moiwa-emoji--args-are-xy-values) 0) (float arg1) 0.0))
                      (ty (if (/= (logand flags moiwa-emoji--args-are-xy-values) 0) (float arg2) 0.0)))
                  (cond
                   ((/= (logand flags moiwa-emoji--we-have-a-scale) 0)
                    (let ((s (/ (moiwa-emoji--s16 buf pos) 16384.0)))
                      (setq a s d-mat s pos (+ pos 2))))
                   ((/= (logand flags moiwa-emoji--we-have-an-x-and-y) 0)
                    (setq a (/ (moiwa-emoji--s16 buf pos) 16384.0)
                          d-mat (/ (moiwa-emoji--s16 buf (+ pos 2)) 16384.0)
                          pos (+ pos 4)))
                   ((/= (logand flags moiwa-emoji--we-have-a-2x2) 0)
                    (setq a (/ (moiwa-emoji--s16 buf pos) 16384.0)
                          b (/ (moiwa-emoji--s16 buf (+ pos 2)) 16384.0)
                          c (/ (moiwa-emoji--s16 buf (+ pos 4)) 16384.0)
                          d-mat (/ (moiwa-emoji--s16 buf (+ pos 6)) 16384.0)
                          pos (+ pos 8))))
                  (let ((sub (moiwa-emoji--glyf-contours buf glyf-off locs comp-gid (1+ d))))
                    (when sub
                      (setq all (nconc all (moiwa-emoji--transform sub a b c d-mat tx ty))))))
                (setq more (/= (logand flags moiwa-emoji--more-components) 0))))
            all))
         (t nil))))))

;;; リサンプリング・正規化・画数ベクタ生成

(defun moiwa-emoji--default-cp-p (cp)
  (or (and (>= cp #x2600) (<= cp #x27BF))
      (and (>= cp #x1F300) (<= cp #x1FAFF))))

(defun moiwa-emoji--resample (pts n)
  "PTS ((x . y) ...) を N 点にリサンプリングする."
  (if (< (length pts) 2)
      (cl-loop repeat n collect (or (car pts) '(0.0 . 0.0)))
    (let* ((arr (vconcat pts))
           (len (length arr))
           (cum (make-vector len 0.0))
           (total 0.0))
      (cl-loop for i from 1 below len
               for p0 = (aref arr (1- i))
               for p1 = (aref arr i)
               for dx = (- (car p1) (car p0))
               for dy = (- (cdr p1) (cdr p0))
               do (setq total (+ total (sqrt (+ (* dx dx) (* dy dy)))))
                  (aset cum i total))
      (if (<= total 1e-9)
          (cl-loop repeat n collect (car pts))
        (cl-loop for k from 0 below n
                 for target = (* total (/ (float k) (1- n)))
                 collect
                 (let ((i 1))
                   (while (and (< i (1- len)) (< (aref cum i) target))
                     (cl-incf i))
                   (let* ((s0 (aref cum (1- i)))
                          (s1 (aref cum i))
                          (p0 (aref arr (1- i)))
                          (p1 (aref arr i))
                          (r (if (> (- s1 s0) 1e-9)
                                 (/ (- target s0) (- s1 s0))
                               0.0)))
                     (cons (+ (car p0) (* r (- (car p1) (car p0))))
                           (+ (cdr p0) (* r (- (cdr p1) (cdr p0))))))))))))

(defun moiwa-emoji--normalize-strokes (strokes &optional scale)
  (let* ((s (float (or scale 1.0)))
         (n (max 4 moiwa-emoji-resample-points))
         (pts (apply #'append strokes)))
    (when pts
      (let* ((min-x (cl-loop for (x . _) in pts minimize x))
             (max-x (cl-loop for (x . _) in pts maximize x))
             (min-y (cl-loop for (_ . y) in pts minimize y))
             (max-y (cl-loop for (_ . y) in pts maximize y))
             (span (max 1e-6 (- max-x min-x) (- max-y min-y)))
             (ox (/ (- span (- max-x min-x)) 2.0))
             (oy (/ (- span (- max-y min-y)) 2.0)))
        (vconcat
         (cl-loop for st in strokes
                  for sp = (moiwa-emoji--resample st n)
                  collect
                  (vconcat
                   (cl-loop for (x . y) in sp
                            collect (cons (* s (/ (+ (- x min-x) ox) span))
                                          (* s (/ (+ (- y min-y) oy) span)))))))))))

(defun moiwa-emoji-build-vector (ttf-file &optional cp-pred scale max-strokes)
  "TTF-FILE をオンメモリ解析し、`moiwa-dict-by-strokes' 互換の画数ベクタを返す."
  (let* ((buf (moiwa-emoji--read-bytes ttf-file))
         (tables (moiwa-emoji--table-dir buf))
         (loc-fmt (moiwa-emoji--loc-format buf tables))
         (num-glyphs (moiwa-emoji--num-glyphs buf tables))
         (locs (moiwa-emoji--locs buf tables num-glyphs loc-fmt))
         (glyf-off (plist-get (gethash "glyf" tables) :offset))
         (pred (or cp-pred #'moiwa-emoji--default-cp-p))
         (limit (or max-strokes moiwa-emoji-max-strokes))
         (vec (make-vector (1+ limit) nil))
         (seen-gid (make-hash-table :test 'eql))
         (gid-contours (make-hash-table :test 'eql)))
    (unless glyf-off (error "SFNT に glyf テーブルがありません"))
    (dolist (pr (moiwa-emoji--cmap buf tables))
      (let ((cp (car pr))
            (gid (cdr pr)))
        (when (funcall pred cp)
          (unless (gethash gid seen-gid)
            (puthash gid t seen-gid)
            (puthash gid (moiwa-emoji--glyf-contours buf glyf-off locs gid) gid-contours))
          (let* ((contours (gethash gid gid-contours))
                 (strokes (cl-loop for c in contours
                                   for pts = (cl-loop for (x y _on) in c
                                                      when (and x y)
                                                      collect (cons (float x) (- (float y))))
                                   when (>= (length pts) moiwa-emoji-min-contour-points)
                                   collect (append pts (list (car pts)))))
                 (norm (and strokes (moiwa-emoji--normalize-strokes strokes scale))))
            (when (and norm (> (length norm) 0) (<= (length norm) limit))
              (push (cons (char-to-string cp) norm)
                    (aref vec (length norm))))))))
    (dotimes (i (length vec))
      (aset vec i (nreverse (aref vec i))))
    vec))

(defcustom moiwa-emoji-default-eld-file
  (expand-file-name "moiwa-dict-emoji.eld" "~/gitClones/moiwa/")
  "既定の出力 .eld ファイルパス."
  :type 'file)

;;;###autoload
(defun moiwa-build-emoji (ttf-file &optional out-file cp-pred scale)
  "TTF-FILE からオンメモリ一気通貫で絵文字辞書を構築する.
OUT-FILE を指定すると .eld に書き出し、省略または空文字なら `moiwa-dict-emoji' へ直接セットする."
  (interactive
   (list (read-file-name "Noto 白黒 TTF ファイル: "
                         (file-name-directory moiwa-emoji-default-eld-file)
                         nil t)
         (read-file-name "出力 .eld（空でオンメモリのみ）: "
                         (file-name-directory moiwa-emoji-default-eld-file)
                         moiwa-emoji-default-eld-file
                         nil
                         (file-name-nondirectory moiwa-emoji-default-eld-file))))
  (let ((vec (moiwa-emoji-build-vector ttf-file cp-pred scale)))
    (when (boundp 'moiwa-dict-emoji)
      (setq moiwa-dict-emoji vec))
    (when (and out-file (not (string-empty-p out-file)))
      (when (string-suffix-p ".el" out-file)
        (user-error "安全のため .el ファイル（%s）への書き出しは中止しました。.eld を指定してください" out-file))
      (let ((coding-system-for-write 'utf-8))
        (with-temp-file out-file
          (insert ";;; " (file-name-nondirectory out-file)
                  " --- Emoji stroke dictionary for Moiwa -*- lexical-binding: t; -*-\n"
                  ";;\n"
                  ";; Derived from Noto Emoji (" (file-name-nondirectory ttf-file) ")\n"
                  ";; Copyright (C) Google LLC\n"
                  ";; License: SIL Open Font License 1.1 (OFL-1.1)\n"
                  ";;   https://scripts.sil.org/OFL\n"
                  ";;\n"
                  ";; Generated by moiwa-build-emoji.el\n\n")
          (let ((print-length nil)
                (print-level nil))
            (pp vec (current-buffer))))))
    vec))

(provide 'moiwa-build-emoji)
;;; moiwa-build-emoji.el ends here
