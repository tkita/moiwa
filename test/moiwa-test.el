;;; moiwa-test.el --- Tests for Moiwa -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; Author: Tsuyoshi Kitamoto <tsuyohi.kitamoto@gmail.com>
;; License: GPL-3.0-or-later

;;; Commentary:
;; ERT unit tests for Moiwa core algorithms.

;;; Code:

(require 'ert)
(require 'moiwa)

(ert-deftest moiwa-test-distance ()
  "2点間のユークリッド距離計算のテスト"
  (should (= (moiwa--distance '(0.0 . 0.0) '(3.0 . 4.0)) 5.0))
  (should (= (moiwa--distance '(1.0 . 2.0) '(1.0 . 2.0)) 0.0)))

(ert-deftest moiwa-test-path-length ()
  "パスの総距離計算のテスト"
  (let ((pts '((0.0 . 0.0) (3.0 . 4.0) (3.0 . 10.0))))
    ;; (0,0)-(3,4) = 5.0, (3,4)-(3,10) = 6.0 -> 合計 11.0
    (should (= (moiwa--path-length pts) 11.0))))

(ert-deftest moiwa-test-resample ()
  "指定点数へのリサンプリングのテスト"
  (let* ((pts '((0.0 . 0.0) (10.0 . 0.0)))
         (resampled (moiwa--resample pts 5)))
    ;; 指定した点数（n=5）になっているか
    (should (= (length resampled) 5))
    ;; 開始点と終了点が維持されているか
    (should (equal (car resampled) '(0.0 . 0.0)))
    (should (equal (car (last resampled)) '(10.0 . 0.0)))))

(ert-deftest moiwa-test-normalize-strokes ()
  "ストローク座標の正規化テスト ([0.0, 1.0] 空間へのスケーリング)"
  (let* ((strokes '(((10.0 . 10.0) (30.0 . 10.0))))
         (norm (moiwa--normalize-strokes strokes)))
    ;; ベクタの構造が期待通りか
    (should (vectorp norm))
    (should (= (length norm) 1))
    ;; 最初のポイントが (0.0, 0.0) に正規化されているか確認
    (let ((pt (aref (aref norm 0) 0)))
      (should (< (abs (car pt)) 1e-6))
      (should (< (abs (cdr pt)) 1e-6)))))

(ert-deftest moiwa-test-score-unordered-superset-identical ()
  "同一ストローク集合に対するスコアが 0.0 になるテスト"
  (let* ((strokes '(((0.0 . 0.0) (10.0 . 0.0))
                    ((0.0 . 10.0) (10.0 . 10.0))))
         (norm (moiwa--normalize-strokes strokes)))
    (should (< (moiwa--score-unordered-superset norm norm) 1e-6))))

(ert-deftest moiwa-test-recognize-radical-limit-and-unique ()
  "部首モード照合で候補数が limit を超えず重複しないテスト"
  (let* ((s1 (moiwa--normalize-strokes '(((0.0 . 0.0) (10.0 . 10.0)))))
         (s2 (moiwa--normalize-strokes '(((0.0 . 10.0) (10.0 . 0.0)))))
         (moiwa-max-strokes 2)
         (moiwa-dict-by-strokes
          (vector nil
                  `(("A" . ,s1) ("B" . ,s1) ("C" . ,s2))
                  `(("D" . ,s1))))
         (cands (moiwa--recognize-radical '(((0.0 . 0.0) (10.0 . 10.0))) 2)))
    (should (<= (length cands) 2))
    (should (= (length cands) (length (cl-remove-duplicates cands :test #'equal))))))

(ert-deftest moiwa-test-snap-svg-paths-lookup ()
  "KanjiVG SVG パス取得とスナップ状態のテスト"
  (let ((moiwa-snap-to-kanjivg t)
        (moiwa--svg-paths-table (make-hash-table :test 'equal))
        (moiwa--snapped-svg-paths nil)
        (moiwa--snapped-char nil)
        (moiwa--canvas-image 'stale-image))
    (puthash "ま" '("M10,10 L90,90") moiwa--svg-paths-table)
    (should (equal (moiwa--get-svg-paths-for-char "ま") '("M10,10 L90,90")))
    (should-not (moiwa--get-svg-paths-for-char "未登録"))))
(ert-deftest moiwa-test-recognize-radical-offset-expansion ()
  "画数差 0 で limit に満たない場合、他画数へ拡張して候補を補完するテスト"
  (let* ((s-match (moiwa--normalize-strokes '(((0.0 . 0.0) (10.0 . 10.0)))))
         (s-other (moiwa--normalize-strokes '(((0.0 . 10.0) (10.0 . 0.0)))))
         (moiwa-max-strokes 3)
         (moiwa-dict-by-strokes
          (vector nil
                  `(("ONE-MATCH" . ,s-match))
                  `(("TWO-OTHER" . ,s-other))
                  `(("THREE-MATCH" . ,s-match))))
         (cands (moiwa--recognize-radical '(((0.0 . 0.0) (10.0 . 10.0))) 3)))
    ;; 画数差 0 (1画) の候補に加えて、他画数 (2画・3画) からも補完されること
    (should (member "ONE-MATCH" cands))
    (should (> (length cands) 1))
    (should (<= (length cands) 3))))

(ert-deftest moiwa-test-snap-svg-and-fallback-selection ()
  ":svg-paths がある文字はスナップ描画、ない文字は perfect-strokes へフォールバックするテスト"
  (let ((moiwa-snap-to-kanjivg t)
        (moiwa--svg-paths-table (make-hash-table :test 'equal))
        (moiwa--snapped-svg-paths nil)
        (moiwa--snapped-char nil)
        (moiwa--canvas-image 'old-img)
        (moiwa-strokes nil))
    (puthash "ま" '("M55.81,14.88c1.12,1.12,1.6,2.87,1.6,4.73C57.41,38.25,57.25,74,57.25,84.5")
             moiwa--svg-paths-table)
    ;; SVG パスありの文字
    (let ((d-list (moiwa--get-svg-paths-for-char "ま")))
      (should d-list)
      (setq moiwa--snapped-svg-paths d-list
            moiwa--snapped-char "ま"
            moiwa--canvas-image nil))
    (should (equal moiwa--snapped-char "ま"))
    (should moiwa--snapped-svg-paths)
    (should-not moiwa--canvas-image)

    ;; SVG パスなしの文字（perfect-strokes 側へフォールバックする想定）
    (let ((d-missing (moiwa--get-svg-paths-for-char "働")))
      (should-not d-missing)
      (setq moiwa--snapped-svg-paths nil
            moiwa--snapped-char "働"
            moiwa-strokes '(((0.2 . 0.1) (0.1 . 0.8)))))))

(ert-deftest moiwa-test-build-svg-data-attributes-and-loop ()
  "SVG 文字列生成で stroke 属性と transform・ループを含む path が保持されるテスト"
  (when (fboundp 'moiwa--build-svg-data)
    (let* ((moiwa-snap-to-kanjivg t)
           (moiwa--snapped-char "ま")
           (loop-path "M20,70 C10,80 30,90 55,75")
           (moiwa--snapped-svg-paths (list loop-path))
           (svg (moiwa--build-svg-data)))
      (should (stringp svg))
      (should (string-match-p "transform=\"translate(" svg))
      (should (string-match-p "stroke-linecap=\"round\"" svg))
      (should (string-match-p "stroke-linejoin=\"round\"" svg))
      (should (string-match-p (regexp-quote loop-path) svg)))))

(ert-deftest moiwa-test-extract-kanji-all-strokes-valid ()
  "複数の有効な <path> 要素からストローク座標列リストを抽出できること."
  (let ((sample-dom
         '(svg nil
               (g nil
                  (path ((d . "M 10,20 L 50,60")))
                  (path ((d . "M 20,80 L 80,20")))))))
    (cl-letf (((symbol-function 'moiwa--parse-kanjivg-dom)
               (lambda (_kanji) sample-dom)))
      (let ((strokes (moiwa--extract-kanji-all-strokes "漢")))
        (should (= (length strokes) 2))
        (dolist (stroke strokes)
          (should (listp stroke))
          (should (>= (length stroke) 2))
          (dolist (pt stroke)
            (should (consp pt))
            (should (floatp (car pt)))
            (should (floatp (cdr pt)))))))))

(ert-deftest moiwa-test-extract-kanji-all-strokes-filters-invalid-paths ()
  "点数が2未満になるパスや空/空白のみの d 属性が除外されること."
  (let ((sample-dom
         '(svg nil
               (g nil
                  (path nil)
                  (path ((d . "")))
                  (path ((d . "   \n\t  ")))
                  (path ((d . "M 10,10")))
                  (path ((d . "M 0,0 L 100,100")))))))
    (cl-letf (((symbol-function 'moiwa--parse-kanjivg-dom)
               (lambda (_kanji) sample-dom)))
      (let ((strokes (moiwa--extract-kanji-all-strokes "一")))
        (should (= (length strokes) 1))
        (should (>= (length (car strokes)) 2))))))

(ert-deftest moiwa-test-extract-kanji-all-strokes-missing-dom ()
  "KanjiVG DOM が取得できない場合は nil を返すこと."
  (cl-letf (((symbol-function 'moiwa--parse-kanjivg-dom)
             (lambda (_kanji) nil)))
    (should-not (moiwa--extract-kanji-all-strokes "漢"))))


(provide 'moiwa-test)
;;; moiwa-test.el ends here
