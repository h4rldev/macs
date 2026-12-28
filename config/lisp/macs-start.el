;;; macs-start.el --- Dashboard config / implementation - -*- lexical-binding: t; -*-
;;; Commentary:
;;; Sets up the macs's start dashboard, such as projects, and overall layout.
;;;
;;; Code:

(require 'treemacs)
(require 'project)

;;; Start screen
(defgroup macs nil
  "Macs start screen."
  :group 'emacs)

(defcustom macs-project-roots
  (or (seq-filter #'file-directory-p
                  (mapcar #'expand-file-name
                          '("~/projects" "~/Projects" "~/code" "~/src"
                            "~/dev" "~/repos" "~/git")))
      (list (expand-file-name "~/projects")))
  "Directories scanned for projects by the macs start screen.
Set this to your projects directory, e.g. (list \"~/work\")."
  :type '(repeat directory)
  :group 'macs)

(defconst macs-start-recent-count 10
  "How many recent projects the macs dashboard shows by default.")

(defvar-local macs-start-show-all nil
  "When non-nil, the macs dashboard lists every known project.")

(defvar-local macs-start--filter nil
  "Case-insensitive fuzzy filter for the macs dashboard, or nil.")

(defvar macs-start--scanning nil
  "Non-nil while `macs-start-scan' is running.")
(defvar macs-start--last-scan nil
  "Time of the last completed project scan, or nil.")
(defvar macs-start--refreshing nil
  "Non-nil while project mtimes are being recomputed.")
(defvar macs-start--last-refresh nil
  "Time of the last completed mtime refresh, or nil.")

(defconst macs-start-banner
  '("  _____ _____    ____   ______"
    " /     \\\\__  \\ _/ ___\\ /  ___/"
    "|  Y Y  \\/ __ \\\\  \\___ \\___ \\ "
    "|__|_|  (____  /\\___  >____  >"
    "      \\/     \\/     \\/     \\/ ")
  "ASCII banner for the macs dashboard.")

(defface macs-title '((t :inherit default :weight extra-bold :height 1.4))
  "Face for the macs dashboard banner."
  :group 'macs)
(defface macs-dim '((t :inherit shadow))
  "Dimmed face for paths and hints on the macs dashboard."
  :group 'macs)

(defun macs-open-project (dir)
  "Make DIR the active project, open the explorer on it, and visit it in Dired."
  (setq default-directory (file-name-as-directory dir))
  (let ((main (selected-window)))
    (treemacs-add-and-display-current-project-exclusively)
    (when-let* ((buf (treemacs-get-local-buffer)))
      (with-current-buffer buf
        (goto-char (point-min))
        (when-let* ((btn (treemacs-current-button)))
          (unless (treemacs-is-node-expanded? btn)
            (treemacs--expand-root-node btn)))))
    (when (window-live-p main)
      (select-window main)
      (dired dir))))

(defun macs-start--rows (projects)
  "Calculates the starting rows from PROJECTS."
  (mapcar (lambda (d)
            (let ((path (directory-file-name d)))
              (list (file-name-nondirectory path)
                    (abbreviate-file-name (file-name-directory path))
                    d)))
          projects))

(defvar macs-start--mtime-cache-file
  (expand-file-name "macs-projects.eld" user-emacs-directory)
  "Where the project mtime cache is persisted between sessions.")

(defvar macs-start--mtime-cache
  (when (file-readable-p macs-start--mtime-cache-file)
    (with-temp-buffer
      (insert-file-contents macs-start--mtime-cache-file)
      (read (current-buffer))))
  "Alist of (ROOT . MTIME-SECONDS), loaded from `macs-start--mtime-cache-file'.")

(defconst macs-start--skip-dirs
  '(".git" "node_modules" ".venv" "venv" "target" "build" "dist" ".cache"
    ".direnv" ".mypy_cache" "__pycache__" ".next" ".turbo")
  "Directory names skipped when measuring a project's last edit time.")

(defun macs-start--project-mtime (root)
  "Newest file modification time (seconds) under ROOT."
  (let ((newest 0))
    (dolist (file (ignore-errors
                    (directory-files-recursively
                     root "\\`[^.]" nil
                     (lambda (dir)
                       (not (member (file-name-nondirectory dir)
                                    macs-start--skip-dirs))))))
      (let ((m (ignore-errors
                 (file-attribute-modification-time (file-attributes file)))))
        (when (and m (> (float-time m) newest))
          (setq newest (float-time m)))))
    newest))

(defun macs-start--ranked-projects ()
  "Known project roots, most recently edited first."
  (let ((roots (project-known-project-roots)))
    (if macs-start--mtime-cache
        (sort (copy-sequence roots)
              (lambda (a b)
                (> (or (cdr (assoc a macs-start--mtime-cache)) 0)
                   (or (cdr (assoc b macs-start--mtime-cache)) 0))))
      roots)))

(defun macs-start--fuzzy-match-p (query str)
  "Return non-nil when every token in QUERY matches STR as a subsequence."
  (let ((case-fold-search t))
    (catch 'miss
      (dolist (token (split-string query nil t))
        (let ((pos 0))
          (dolist (ch (string-to-list token))
            (let ((hit (string-match (regexp-quote (char-to-string ch)) str pos)))
              (unless hit (throw 'miss nil))
              (setq pos (1+ hit))))))
      t)))

(defun macs-start--filtered (projects)
  "Return PROJECTS matching `macs-start--filter', or all when it is nil."
  (if (or (null macs-start--filter) (string= macs-start--filter ""))
      projects
    (seq-filter (lambda (dir)
                  (macs-start--fuzzy-match-p macs-start--filter
                                             (abbreviate-file-name dir)))
                projects)))

(defun macs-start--status-string ()
  "Return a one-line summary of the project scan and refresh state."
  (format "%d known   scan: %s   refresh: %s"
          (length (project-known-project-roots))
          (cond (macs-start--scanning "scanning...")
                (macs-start--last-scan
                 (format-time-string "%Y-%m-%d %H:%M:%S" macs-start--last-scan))
                (t "never"))
          (cond (macs-start--refreshing "refreshing...")
                (macs-start--last-refresh
                 (format-time-string "%Y-%m-%d %H:%M:%S" macs-start--last-refresh))
                (t "never"))))

(defun macs-start--project-key (dir)
  "Return the normalized project-list key for DIR."
  (file-name-as-directory (abbreviate-file-name (expand-file-name dir))))

(defun macs-start--scan-roots ()
  "Remember immediate subdirectories of `macs-project-roots' as projects.
Directories do not need version control or a marker file.  Returns the
number of newly remembered projects."
  (let ((known (make-hash-table :test #'equal))
        (added 0))
    (dolist (root (project-known-project-roots))
      (puthash (macs-start--project-key root) t known))
    (dolist (root macs-project-roots)
      (when (file-directory-p root)
        (dolist (dir (directory-files root t "\\`[^.]" t))
          (when (file-directory-p dir)
            (let ((key (macs-start--project-key dir)))
              (unless (gethash key known)
                (project-remember-project (cons 'transient (file-name-as-directory dir)))
                (puthash key t known)
                (setq added (1+ added))))))))
    added))

(defun macs-start--update-mtime-cache (&optional only-missing)
  "Update `macs-start--mtime-cache' for known projects.
With ONLY-MISSING non-nil, only compute projects absent from the cache."
  (let ((changed nil))
    (dolist (root (project-known-project-roots))
      (let ((cell (assoc root macs-start--mtime-cache)))
        (cond ((and only-missing cell))
              (cell
               (setcdr cell (macs-start--project-mtime root))
               (setq changed t))
              (t
               (push (cons root (macs-start--project-mtime root))
                     macs-start--mtime-cache)
               (setq changed t)))))
    (when changed
      (with-temp-file macs-start--mtime-cache-file
        (prin1 macs-start--mtime-cache (current-buffer))))))

(defun macs-start--recompute-mtimes ()
  "Scan known projects for their newest file mtime, then redraw."
  (interactive)
  (setq macs-start--refreshing t)
  (unwind-protect
      (progn
        (setq macs-start--mtime-cache nil)
        (macs-start--update-mtime-cache)
        (setq macs-start--last-refresh (current-time)))
    (setq macs-start--refreshing nil))
  (when (get-buffer "*macs*")
    (with-current-buffer "*macs*"
      (macs-start--redraw)))
  (message "Refreshed project mtimes (%d projects)" (length macs-start--mtime-cache)))

(defun macs-start-refresh ()
  "Rescan project roots, recompute mtimes, and redraw the dashboard."
  (interactive)
  (macs-start--scan-roots)
  (setq macs-start--last-scan (current-time))
  (macs-start--recompute-mtimes))

(defun macs-start--pad (line-width win-width)
  "Return the left margin centering LINE-WIDTH in WIN-WIDTH columns."
  (make-string (max 0 (/ (- win-width line-width) 2)) ?\s))

(defun macs-start--redraw ()
  "Refreshes the macs dashboard, recentering and refetching new projects."
  (interactive)
  (let* ((inhibit-read-only t)
         (all (macs-start--ranked-projects))
         (base (if macs-start-show-all
                   all
                 (seq-take all macs-start-recent-count)))
         (projects (macs-start--filtered base))
         (rows (macs-start--rows projects))
         (filtered (and macs-start--filter
                        (not (string= macs-start--filter ""))))
         (sub (if filtered
                  (format "%d of %d %sproject%s matching \"%s\""
                          (length projects)
                          (length base)
                          (if macs-start-show-all "" "recent ")
                          (if (= (length base) 1) "" "s")
                          macs-start--filter)
                (format "%d %sproject%s"
                        (length projects)
                        (if macs-start-show-all "" "recent ")
                        (if (= (length projects) 1) "" "s"))))
         (status (macs-start--status-string))
         (hint "r scan   R new   a all/recent   s search   ? status   g refresh   d open dir   q quit")
         (row-widths (mapcar (lambda (r) (+ (length (nth 0 r)) 2 (length (nth 1 r))))
                             rows))
         (banner-scale (if (display-graphic-p)
                           (let ((h (face-attribute 'macs-title :height)))
                             (if (numberp h) h 1.0))
                         1.0))
         (banner-width (round (* banner-scale
                                 (apply #'max (mapcar #'length macs-start-banner)))))
         (list-width (if row-widths (apply #'max row-widths) 0))
         (win (get-buffer-window (current-buffer)))
         (win-width (if win (window-width win) (window-width)))
         (banner-pad (macs-start--pad banner-width win-width))
         (list-pad (macs-start--pad list-width win-width)))
    (erase-buffer)
    (dolist (line macs-start-banner)
      (insert banner-pad (propertize (concat line "\n") 'face 'macs-title)))
    (insert "\n" (macs-start--pad (length sub) win-width)
            (propertize sub 'face 'macs-dim) "\n\n")
    (if rows
        (dolist (row rows)
          (insert list-pad)
          (let ((d (nth 2 row)))
            (insert-text-button (nth 0 row)
                                'action (lambda (_) (macs-open-project d))
                                'follow-link t
                                'help-echo d))
          (insert "  ")
          (insert (propertize (nth 1 row) 'face 'macs-dim))
          (insert "\n"))
      (let ((msg (if filtered
                     (format "no projects match \"%s\" (press s to clear)"
                             macs-start--filter)
                   (format "no projects yet, press r to scan %s"
                           (mapconcat #'abbreviate-file-name macs-project-roots ", ")))))
        (insert (macs-start--pad (length msg) win-width)
                (propertize (concat msg "\n") 'face 'macs-dim))))
    (insert "\n" (macs-start--pad (length status) win-width)
            (propertize status 'face 'macs-dim) "\n")
    (insert (macs-start--pad (length hint) win-width)
            (propertize hint 'face 'macs-dim) "\n")
    (let* ((height (if win (window-body-height win) (window-body-height)))
           (lines (count-lines (point-min) (point-max)))
           (pad (max 0 (/ (- height lines) 2))))
      (goto-char (point-min))
      (insert (make-string pad ?\n))
      (let ((btn (next-button (point-min))))
        (when btn (goto-char (button-start btn)))))))

(defun macs-start--window-size-changed (frame)
  "Runs when `'window-size`' is changed and FRAME is *macs*."
  (let ((win (get-buffer-window "*macs*" frame)))
    (when win
      (with-current-buffer "*macs*"
        (macs-start--redraw)))))

(add-hook 'window-size-change-functions #'macs-start--window-size-changed)

(defun macs-start-scan ()
  "Scan `macs-project-roots' for new projects, then refresh."
  (interactive)
  (setq macs-start--scanning t)
  (unwind-protect
      (progn
        (macs-start--scan-roots)
        (macs-start--update-mtime-cache t)
        (setq macs-start--last-scan (current-time)))
    (setq macs-start--scanning nil))
  (macs-start--redraw)
  (message "Project scan complete: %d known projects"
           (length (project-known-project-roots))))

(defun macs-start-toggle-all ()
  "Toggle between recent projects and every known project."
  (interactive)
  (setq macs-start-show-all (not macs-start-show-all))
  (macs-start--redraw))

(define-derived-mode macs-start-mode special-mode "macs"
  "Major mode for the macs dashboard."
  (setq-local truncate-lines t)
  (setq-local display-line-numbers nil)
  (display-line-numbers-mode -1))

(defun macs-open-directory ()
  "Prompt for a directory, remember it as a project, and open it."
  (interactive)
  (let ((dir (read-directory-name "Open directory: " nil nil t)))
    (when (file-directory-p dir)
      (project-remember-project
       (or (project-current nil dir)
           (cons 'transient (file-name-as-directory (expand-file-name dir)))))
      (macs-open-project dir))))

(defun macs-open-or-create-project ()
  "Prompt for a project under the first project root, creating it if needed."
  (interactive)
  (let* ((base (file-name-as-directory
                (or (seq-find #'file-directory-p macs-project-roots)
                    (car macs-project-roots))))
         (names (when (file-directory-p base)
                  (seq-filter
                   (lambda (name)
                     (file-directory-p (expand-file-name name base)))
                   (directory-files base nil "\\`[^.]" t))))
         (name (completing-read
                (format "Project in %s: " (abbreviate-file-name base))
                names))
         (dir (file-name-as-directory (expand-file-name name base))))
    (when (string= name "")
      (user-error "No project name given"))
    (unless (file-directory-p dir)
      (make-directory dir t))
    (let ((key (macs-start--project-key dir)))
      (project-remember-project (cons 'transient dir))
      (macs-start--update-mtime-cache t)
      ;; Empty new dirs have no file mtimes; stamp them so they rank as new.
      (let ((cell (assoc key macs-start--mtime-cache)))
        (unless (and cell (> (cdr cell) 0))
          (if cell
              (setcdr cell (float-time))
            (push (cons key (float-time)) macs-start--mtime-cache))
          (with-temp-file macs-start--mtime-cache-file
            (prin1 macs-start--mtime-cache (current-buffer))))))
    (macs-open-project dir)))

(defun macs-start-search (&optional clear)
  "Filter displayed projects by fuzzy text, updating live while typing.
With prefix arg CLEAR, clear the filter."
  (interactive "P")
  (if clear
      (progn
        (setq macs-start--filter nil)
        (macs-start--redraw))
    (let* ((buf (current-buffer))
           (old macs-start--filter)
           (update
            (lambda ()
              (let ((q (minibuffer-contents)))
                (with-current-buffer buf
                  (setq macs-start--filter (unless (string= q "") q))
                  (macs-start--redraw))))))
      (condition-case nil
          (minibuffer-with-setup-hook
              (lambda ()
                (add-hook 'after-change-functions
                          (lambda (&rest _) (funcall update))
                          nil t))
            (let ((q (read-string "Search projects: " old)))
              (with-current-buffer buf
                (setq macs-start--filter (unless (string= q "") q))
                (macs-start--redraw))))
        (quit
         (with-current-buffer buf
           (setq macs-start--filter old)
           (macs-start--redraw)))))))

(defun macs-start-status ()
  "Show the project scan and mtime refresh status."
  (interactive)
  (message "macs: %s   cache: %s"
           (macs-start--status-string)
           (abbreviate-file-name macs-start--mtime-cache-file)))

(keymap-set macs-start-mode-map "r" #'macs-start-scan)
(keymap-set macs-start-mode-map "a" #'macs-start-toggle-all)
(keymap-set macs-start-mode-map "s" #'macs-start-search)
(keymap-set macs-start-mode-map "?" #'macs-start-status)
(keymap-set macs-start-mode-map "g" #'macs-start-refresh)
(keymap-set macs-start-mode-map "R" #'macs-open-or-create-project)
(keymap-set macs-start-mode-map "d" #'macs-open-directory)

(defun macs-start ()
  "Populate and return the macs start buffer."
  (with-current-buffer (get-buffer-create "*macs*")
    (macs-start-mode)
    (if (null (project-known-project-roots))
        (macs-start-scan)
      (macs-start--redraw))
    (current-buffer)))

(setq initial-buffer-choice #'macs-start)
(provide 'macs-start)
;;; macs-start.el ends here.
