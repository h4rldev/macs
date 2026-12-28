;;; macs-dir-locals.el --- Directory-local variables helpers -*- lexical-binding: t; -*-
;;; Commentary:
;;; Opens .dir-locals.el from a command and pre-trusts every project root
;;; under `macs-project-roots'.
;;;
;;; Code:

(require 'macs-start)

(defun macs-dir-locals--trust-projects ()
  "Trust local variables and content in each project under `macs-project-roots'."
  (dolist (root macs-project-roots)
    (when (file-directory-p root)
      (add-to-list 'trusted-content
                   (file-name-as-directory (abbreviate-file-name root)))
      (add-to-list 'safe-local-variable-directories
                   (file-name-as-directory root))
      (dolist (dir (ignore-errors (directory-files root t "\\`[^.]" t)))
        (when (file-directory-p dir)
          (add-to-list 'safe-local-variable-directories
                       (file-name-as-directory dir)))))))

(macs-dir-locals--trust-projects)

(defun macs-dir-locals-open ()
  "Open the `.dir-locals.el' covering the current buffer.
If none exists, open a new one at the project root, or in the
current directory outside a project."
  (interactive)
  (let* ((found (locate-dominating-file default-directory ".dir-locals.el"))
         (dir (or found
                  (and (project-current)
                       (project-root (project-current)))
                  default-directory)))
    (find-file (expand-file-name ".dir-locals.el" dir))))

(provide 'macs-dir-locals)

;;; macs-dir-locals.el ends here.
