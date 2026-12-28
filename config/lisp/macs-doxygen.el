;;; macs-doxygen.el --- Doxygen highlighting, insertion, completion -*- lexical-binding: t; -*-
;;; Commentary:
;;; Highlights doxygen comments in c-ts-mode/c++-ts-mode, inserts doxygen
;;; blocks with doxymin, and completes @tag/\\tag inside comments via CAPF.
;;;
;;; Code:

(require 'doxymin)
(require 'c-ts-mode)

;; Emacs 31 embeds tree-sitter-doxygen into doc comments when enabled.
(setq c-ts-mode-enable-doxygen t)

;; Doxymin defaults to JavaDoc style with '@', matching the C repos.
(defconst macs-doxygen-tag-words
  '("a" "b" "brief" "c" "code" "cond" "date" "def" "defgroup" "deprecated"
    "details" "dir" "e" "em" "endcode" "endcond" "file" "fn" "ingroup"
    "internal" "invariant" "li" "note" "p" "page" "par" "param" "pre"
    "private" "protected" "public" "ref" "return" "retval" "see" "since"
    "test" "throw" "throws" "todo" "tparam" "version" "warning")
  "Doxygen tags offered after @ or backslash in comments.")

(defun macs-doxygen-completion-at-point ()
  "Complete Doxygen tags after @ or backslash inside a comment."
  (and (derived-mode-p 'c-mode 'c++-mode 'c-ts-mode 'c++-ts-mode)
       (nth 4 (syntax-ppss))
       (let ((end (point)))
         (save-excursion
           (skip-chars-backward "a-zA-Z")
           (and (memq (char-before) '(?@ ?\\))
                (list (point) end macs-doxygen-tag-words
                      :exclusive 'no))))))

(defun macs-doxygen--doxygen-start-p (start)
  "Return non-nil when the comment starting at START is Doxygen."
  (save-excursion
    (goto-char start)
    (looking-at "/\\(?:\\*\\*\\|\\*!\\|//[/!]\\)")))

(defun macs-doxygen--line-indent (pos)
  "Return the leading whitespace of the line containing POS."
  (save-excursion
    (goto-char pos)
    (let ((beg (line-beginning-position)))
      (goto-char beg)
      (skip-chars-forward " \t")
      (buffer-substring-no-properties beg (point)))))

(defun macs-doxygen--normalize-block (start)
  "Align star prefixes in the Doxygen block comment starting at START."
  (save-excursion
    (goto-char start)
    (let* ((open-beg (line-beginning-position))
           (indent (macs-doxygen--line-indent start))
           (prefix (concat indent " "))
           (end (progn
                  (goto-char start)
                  (if (re-search-forward "\\*/" nil t)
                      (match-beginning 0)
                    (point-max))))
           (last-line (save-excursion
                        (goto-char end)
                        (line-number-at-pos))))
      (goto-char open-beg)
      (dotimes (_ (- last-line (line-number-at-pos open-beg)))
        (forward-line 1)
        (when (looking-at "[ \t]*\\(\\*\\)")
          (let ((star (match-beginning 1)))
            (delete-region (line-beginning-position) star)
            (insert prefix)))))))

(defun macs-doxygen-normalize-comment ()
  "Align star prefixes in the Doxygen comment at point."
  (interactive)
  (let* ((ppss (syntax-ppss))
         (start (if (and (nth 4 ppss) (nth 8 ppss))
                    (nth 8 ppss)
                  (save-excursion
                    (beginning-of-line)
                    (cond
                     ((looking-at "/\\*\\*\\|/\\*!") (point))
                     ((re-search-backward "/\\*\\*\\|/\\*!" nil t)
                      (match-beginning 0)))))))
    (unless (and start (macs-doxygen--doxygen-start-p start))
      (user-error "Not inside a Doxygen block comment"))
    (macs-doxygen--normalize-block start)))

(defun macs-doxygen-newline ()
  "Insert a newline, continuing Doxygen comments with aligned markup."
  (interactive)
  (let* ((ppss (syntax-ppss))
         (start (nth 8 ppss)))
    (if (not (and (nth 4 ppss) start (macs-doxygen--doxygen-start-p start)))
        (newline nil t)
      (let ((indent (macs-doxygen--line-indent start)))
        (if (eq (char-after (1+ start)) ?*)
            (insert "\n" indent " * ")
          (insert "\n" indent
                  (buffer-substring-no-properties start (+ start 3)) " "))))))

(defun macs-doxygen--normalize-after-insert (orig &rest args)
  "Run ORIG with ARGS, then normalize the inserted Doxygen comment."
  (let ((start (point))
        end)
    (apply orig args)
    (setq end (point))
    (save-excursion
      (goto-char start)
      (when (re-search-forward "/\\*\\*\\|/\\*!" end t)
        (macs-doxygen--normalize-block (match-beginning 0))))))

(advice-add 'doxymin-insert-file-comment :around #'macs-doxygen--normalize-after-insert)
(advice-add 'doxymin-insert-function-comment :around #'macs-doxygen--normalize-after-insert)

(defun macs-doxygen--setup ()
  "Enable Doxygen editing helpers in the current buffer."
  (add-hook 'completion-at-point-functions
            #'macs-doxygen-completion-at-point 0 t)
  (local-set-key (kbd "RET") #'macs-doxygen-newline)
  (keymap-set doxymin-mode-map "C-x C-d n" #'macs-doxygen-normalize-comment)
  (doxymin-mode 1))

(dolist (hook '(c-mode-hook c++-mode-hook c-ts-mode-hook c++-ts-mode-hook))
  (add-hook hook #'macs-doxygen--setup))

(provide 'macs-doxygen)

;;; macs-doxygen.el ends here.
