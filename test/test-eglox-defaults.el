;;; test-eglox-defaults.el --- Settings lifecycle tests -*- lexical-binding: t; -*-
;;; Commentary:
;; Check configuration settings and restoration.
;;; Code:
(require 'ert)
(require 'cl-lib)
(require 'eglox)

(defvar eglox-test-setting 'original)
(defvar yaml-pro-mode)
(defvar builder-elisp-mode)

(ert-deftest eglox-settings-apply-and-restore ()
  (let ((eglox-test-setting 'original)
        (eglox-settings '((eglox-test-setting . nil)
                          (eglox-test-unbound . new)))
        (eglox--saved-settings nil))
    (unwind-protect
        (progn
          (makunbound 'eglox-test-unbound)
          (eglox--apply-settings)
          (should-not (default-value 'eglox-test-setting))
          (should (eq (default-value 'eglox-test-unbound) 'new))
          (eglox--restore-settings)
          (should (eq (default-value 'eglox-test-setting) 'original))
          (should-not (default-boundp 'eglox-test-unbound)))
      (eglox--restore-settings)
      (makunbound 'eglox-test-unbound))))

(ert-deftest eglox-electric-pair-settings-apply-and-restore ()
  "Electric pair pairs are added on apply and removed on restore."
  (require 'elec-pair)
  (let ((orig (default-value 'electric-pair-pairs))
        (eglox--saved-settings nil))
    (unwind-protect
        (progn
          (set-default 'electric-pair-pairs '((?\" . ?\")))
          (eglox--apply-settings)
          (should (member '(?< . ?>) (default-value 'electric-pair-pairs)))
          (should (member '(?{ . ?}) (default-value 'electric-pair-pairs)))
          (should (member '(?\[ . ?\]) (default-value 'electric-pair-pairs)))
          (should (member '(?\" . ?\") (default-value 'electric-pair-pairs)))
          (eglox--restore-settings)
          (should (equal (default-value 'electric-pair-pairs) '((?\" . ?\")))))
      (set-default 'electric-pair-pairs orig))))

(ert-deftest eglox-global-mode-rolls-back-on-error ()
  "A failed activation releases the project integration it acquired."
  (let ((eglox-global-mode nil)
        (eglox--global-active nil)
        (eglox--owns-project-mode nil)
        (eglox-project-mode nil))
    (cl-letf (((symbol-function 'eglox-project-mode)
               (lambda (arg) (setq eglox-project-mode (> arg 0))))
              ((symbol-function 'eglox--apply-settings)
               (lambda (&rest _) (error "test failure"))))
      (should-error (eglox-global-mode 1))
      (should-not eglox-global-mode)
      (should-not eglox--global-active)
      (should-not eglox-project-mode)
      (should-not eglox--owns-project-mode))))

(ert-deftest eglox-project-starts-on-demand-and-cleans-up ()
  "Global mode defers its project integration and owns its lifecycle."
  (let ((eglox-global-mode nil)
        (eglox--global-active nil)
        (eglox--owns-project-mode nil)
        (eglox-project-mode nil)
        (prog-mode-hook nil)
        (cmdr-spec-projectile-activate-hook nil)
        (calls nil))
    (cl-letf (((symbol-function 'eglox-project-mode)
               (lambda (arg) (push arg calls) (setq eglox-project-mode (> arg 0))))
              ((symbol-function 'eglox-projectile-warm-cache-for-buffer) #'ignore)
              ((symbol-function 'featurep)
               (let ((original (symbol-function 'featurep)))
                 (lambda (feature &optional subfeature)
                   (and (not (eq feature 'projectile))
                        (funcall original feature subfeature))))))
      (unwind-protect
          (progn
            (eglox-global-mode 1)
            (should-not calls)
            (run-hooks 'prog-mode-hook)
            (should (equal calls '(1)))
            (run-hooks 'cmdr-spec-projectile-activate-hook)
            (should (equal calls '(1)))
            (eglox-global-mode -1)
            (should (equal calls '(-1 1)))
            (should-not (memq #'eglox--start-project-mode prog-mode-hook))
            (should-not (memq #'eglox--start-project-mode
                              cmdr-spec-projectile-activate-hook)))
        (eglox-global-mode -1)))))

(ert-deftest eglox-project-preserves-existing-mode ()
  "Do not claim or disable a project mode enabled by another caller."
  (let ((eglox--global-active t)
        (eglox-enable-project-mode t)
        (eglox--owns-project-mode nil)
        (eglox-project-mode t))
    (cl-letf (((symbol-function 'eglox-project-mode)
               (lambda (&rest _) (ert-fail "Unexpected mode call"))))
      (eglox--start-project-mode)
      (should-not eglox--owns-project-mode))))

(ert-deftest eglox-project-does-not-start-after-disable ()
  "Removing global mode before first use leaves project integration dormant."
  (let ((eglox--global-active nil)
        (eglox-enable-project-mode t)
        (eglox-project-mode nil))
    (cl-letf (((symbol-function 'eglox-project-mode)
               (lambda (&rest _) (ert-fail "Unexpected mode call"))))
      (eglox--start-project-mode))))

(ert-deftest eglox-project-start-is-reentrant ()
  "A Projectile activation callback during loading cannot start twice."
  (let ((eglox--global-active t)
        (eglox-enable-project-mode t)
        (eglox--owns-project-mode nil)
        (eglox-project-mode nil)
        (calls 0))
    (cl-letf (((symbol-function 'eglox-project-mode)
               (lambda (_arg)
                 (setq calls (1+ calls))
                 (eglox--start-project-mode)
                 (setq eglox-project-mode t))))
      (eglox--start-project-mode)
      (should (= calls 1))
      (should eglox--owns-project-mode))))

(ert-deftest eglox-local-mode-setups ()
  (with-temp-buffer
    (eglox--go-setup)
    (should (= fill-column eglox-go-fill-column))
    (should-not compilation-error-screen-columns))
  (with-temp-buffer
    (eglox--python-setup)
    (should (= fill-column eglox-python-fill-column))
    (should (= tab-width eglox-python-tab-width)))
  (with-temp-buffer
    (let ((buffer-file-name "/tmp/example.rs"))
      (eglox--rustic-setup)
      (should-not compilation-ask-about-save)))
  (let ((eglox-enable-yaml-pro t)
        (yaml-pro-mode nil))
    (cl-letf (((symbol-function 'yaml-pro-mode)
               (lambda (arg) (setq-local yaml-pro-mode (> arg 0)))))
      (with-temp-buffer
        (eglox--yaml-setup)
        (should (= tab-width eglox-yaml-tab-width))
        (should yaml-pro-mode))))
  (let ((eglox-enable-builder-elisp t)
        (builder-elisp-mode nil))
    (cl-letf (((symbol-function 'builder-elisp-mode)
               (lambda (arg) (setq-local builder-elisp-mode (> arg 0)))))
      (with-temp-buffer
        (eglox--elisp-setup)
        (should builder-elisp-mode)))))

(defvar eglox-test-hook-a nil)
(defvar eglox-test-hook-b nil)

(ert-deftest eglox-modes-merge-and-initialize ()
  (let* ((current '(("\\.py\\'" . python-mode)
                    ("\\.el\\'" . emacs-lisp-mode)))
         (new '(("\\.py\\'" . python-ts-mode)
                ("\\.go\\'" . go-ts-mode)))
         (merged (eglox-modes-merge-alist current new)))
    (should (equal merged
                   '(("\\.py\\'" . python-ts-mode)
                     ("\\.go\\'" . go-ts-mode)
                     ("\\.el\\'" . emacs-lisp-mode)))))
  (let ((auto-mode-alist '(("\\.py\\'" . python-mode))))
    (eglox-modes-initialize)
    (should (eq (cdr (assoc "\\.py\\'" auto-mode-alist)) 'python-ts-mode))
    (should (eq (cdr (assoc "\\.rs\\'" auto-mode-alist)) 'rustic-mode))))

(ert-deftest eglox-configurable-mode-hooks ()
  (let ((eglox-test-hook-a nil)
        (eglox-test-hook-b nil)
        (eglox-mode-hooks '((eglox-test-hook-a . eglox-ensure)
                            (eglox-test-hook-b . (eglox--go-setup eglox-ensure)))))
    (eglox--add-hooks)
    (should (equal eglox-test-hook-a '(eglox-ensure)))
    (should (equal (sort (copy-sequence eglox-test-hook-b) #'string<)
                   '(eglox--go-setup eglox-ensure)))
    (eglox--remove-hooks)
    (should-not eglox-test-hook-a)
    (should-not eglox-test-hook-b)))

(ert-deftest eglox-default-settings-include-inferior-lisp-program ()
  "Confirm `eglox-settings' configures `inferior-lisp-program'."
  (should (equal (cdr (assq 'inferior-lisp-program eglox-settings))
                 "sbcl")))

(defvar yaml-mode-hook)

(ert-deftest eglox-global-shim-defers-heavy-eglox-and-elec-pair ()
  "Enabling `eglox-global-mode' defers `eglox' and `elec-pair' until code use."
  (require 'eglox-global)
  (let ((was-enabled (bound-and-true-p eglox-global-mode))
        (was-active (bound-and-true-p eglox--global-active))
        (was-init (bound-and-true-p eglox-global--initialized))
        (prog-mode-hook nil)
        (yaml-mode-hook nil)
        (exec-calls 0))
    (unwind-protect
        (progn
          (when was-enabled (eglox-global-mode -1))
          (cl-letf (((symbol-function 'featurep)
                     (lambda (feat &optional _sub)
                       (not (eq feat 'eglox))))
                    ((symbol-function 'executable-find)
                     (lambda (&rest _) (cl-incf exec-calls) nil)))
            (eglox-global-mode 1)
            (should (= exec-calls 0))
            (should (memq #'eglox-global--mode-setup prog-mode-hook))
            (should (memq #'eglox-global--mode-setup yaml-mode-hook))
            (should (advice-member-p #'eglox-global--ensure-setup 'eglox-describe-symbol-dwim))))
      (eglox-global-mode -1)
      (setq eglox--global-active was-active
            eglox-global--initialized was-init)
      (when was-enabled (eglox-global-mode 1)))))

(provide 'test-eglox-defaults)
;;; test-eglox-defaults.el ends here
