;;; macs-explorer.el --- Treemacs setup. - -*- lexical-binding: t; -*-
;;; Commentary:
;;; Sets up treemac's defaults,
;;; and enables a few features.
;;;
;;; Code:

(require 'treemacs)
(require 'treemacs-nerd-icons)

(setq treemacs-width 30
      treemacs-position 'left
      treemacs-select-when-already-in-treemacs 'stay)

(with-eval-after-load 'treemacs
  (treemacs-follow-mode 1)
  (require 'treemacs-nerd-icons)
  (treemacs-nerd-icons-config))

(defun macs--explorer-root-frame (&rest _)
  "Select the top-level frame before opening the explorer."
  (let ((frame (macs--root-frame)))
    (unless (eq frame (selected-frame))
      (select-frame-set-input-focus frame))))

(advice-add 'treemacs :before #'macs--explorer-root-frame)
(advice-add 'treemacs-select-window :before #'macs--explorer-root-frame)

(global-set-key (kbd "C-c e") #'treemacs)
(global-set-key (kbd "C-S-e")   #'treemacs-select-window)

(add-hook 'treemacs-post-buffer-init-hook
          (lambda () (display-line-numbers-mode -1)))

(provide 'macs-explorer)
;;; macs-explorer.el ends here
