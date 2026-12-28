;;; macs-doxygen.el --- Doxygen highlighting, insertion, completion -*- lexical-binding: t; -*-
;;; Commentary:
;;; Highlights doxygen comments in c-ts-mode/c++-ts-mode, inserts doxygen
;;; blocks with doxymin, and completes @tag/\\tag inside comments via CAPF.
;;;
;;; Code:

(require 'doxymin)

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

(defun macs-doxygen--setup ()
  "Enable Doxygen editing helpers in the current buffer."
  (add-hook 'completion-at-point-functions
            #'macs-doxygen-completion-at-point 0 t)
  (doxymin-mode 1))

(dolist (hook '(c-mode-hook c++-mode-hook c-ts-mode-hook c++-ts-mode-hook))
  (add-hook hook #'macs-doxygen--setup))

(provide 'macs-doxygen)

;;; macs-doxygen.el ends here.
