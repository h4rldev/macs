;;; macs-lsp.el --- LSP Specifics - -*- lexical-binding: t; -*-
;;; Commentary:
;;; Sets up eglot for general lsp use,
;;; And sets up elisp linting.
;;;
;;; Code:

(require 'eglot)

;;; LSP
(setq eglot-autoshutdown t
      eglot-sync-connect nil
      eglot-connect-timeout 60
      eglot-events-buffer-config '(:size 0 :format full)
      flymake-inline-diagnostics 'short)

(add-hook 'emacs-lisp-mode-hook #'flymake-mode)

(defun macs-trust-dir ()
  "Trust the current project (or directory) for elisp compilation, persistently."
  (interactive)
  (let ((dir (file-name-as-directory
              (abbreviate-file-name
               (if-let* ((proj (project-current)))
                   (project-root proj)
                 default-directory)))))
    (add-to-list 'trusted-content dir)
    (customize-save-variable 'trusted-content trusted-content)
    (dolist (buf (buffer-list))
      (with-current-buffer buf
        (when (and (bound-and-true-p flymake-mode)
                   (trusted-content-p))
          (flymake-start nil t))))
    (message "Trusted %s" dir)))

(defun macs-eglot-maybe ()
  "Run `eglot-ensure' for known modes, but not GLSL.
`glsl-ts-mode' derives from `c-ts-mode', so eglot would otherwise
attach clangd and flag GLSL as invalid C++."
  (require 'eglot)
  (when (and (cdr (eglot--lookup-mode major-mode))
             (not (eq major-mode 'glsl-ts-mode)))
    (eglot-ensure)))


(add-hook 'prog-mode-hook #'macs-eglot-maybe)
(with-eval-after-load 'eglot
  (define-key eglot-mode-map (kbd "C-c a") #'eglot-code-actions)
  (define-key eglot-mode-map (kbd "C-c f") #'eglot-format-buffer)
  (define-key eglot-mode-map (kbd "C-c r") #'eglot-rename))

(provide 'macs-lsp)
;;; macs-lsp.el ends here
