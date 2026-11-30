;;; test-eglox-keys.el --- Tests for eglox global keymap ownership -*- lexical-binding: t; -*-

;;; Commentary:
;; eglox owns its bindings.  These tests pin the global eglot-ecosystem
;; bindings that used to live in cmdr's eglox and consult-eglot specs.

;;; Code:
(require 'ert)
(require 'eglox)

(ert-deftest eglox-keys/global-mode-map-holds-ecosystem-bindings ()
  (should (eq (keymap-lookup eglox-global-mode-map "C-c h s")
              #'eglox-describe-symbol-dwim))
  (should (eq (keymap-lookup eglox-global-mode-map "C-c h a")
              #'consult-eglot-symbols))
  (should (eq (keymap-lookup eglox-global-mode-map "C-x C-b s")
              #'projectile-save-project-buffers-picker)))

(ert-deftest eglox-keys/global-mode-map-keeps-eglot-prefix ()
  (should (eq (keymap-lookup eglox-global-mode-map "C-c l") eglox-command-map)))

(provide 'test-eglox-keys)
;;; test-eglox-keys.el ends here
