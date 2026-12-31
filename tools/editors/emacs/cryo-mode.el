;;; cryo-mode.el --- Editing Cryo -*- lexical-binding: t -*-

;; Version: 2.0
;; Package-Requires: ((emacs "29.1"))
;; Keywords: languages

;;; Commentary:

;; Colours, indentation by the rules of `cryo fmt', and the compiler's errors in
;; `M-x compile'.  `M-x eglot' starts the language server, `cryolsp'.

;;; Code:

(require 'compile)
(require 'project)
(require 'subr-x)

(defgroup cryo nil "Editing Cryo." :group 'languages)

(defcustom cryo-indent-offset 4 "How far a block is indented." :type 'integer :safe #'integerp)

;; ---- Texts, characters and comments ----

(defvar cryo-mode-syntax-table
  (let ((table (make-syntax-table)))
    (modify-syntax-entry ?/ ". 124b" table)
    (modify-syntax-entry ?* ". 23" table)
    (modify-syntax-entry ?\n "> b" table)
    (modify-syntax-entry ?\" "\"" table)
    (modify-syntax-entry ?\\ "\\" table)
    (modify-syntax-entry ?' "." table)
    (modify-syntax-entry ?_ "_" table)
    (dolist (operator '(?+ ?- ?% ?& ?| ?^ ?= ?< ?> ?! ?~ ?# ?$ ?@ ?? ?:))
      (modify-syntax-entry operator "." table))
    table))

(defconst cryo--character
  "'\\(?:[^'\\\n]\\|\\\\\\(?:[nrtab0fv\\'\"]\\|x[[:xdigit:]]\\{2\\}\\|u{[[:xdigit:]]+}\\|[0-7]\\{1,3\\}\\)\\)'")

(defun cryo--set-syntax (position syntax)
  (put-text-property position (1+ position) 'syntax-table (string-to-syntax syntax)))

(defun cryo--end-of-raw (hashes end)
  "Pass the raw text point is in, which HASHES `#' follow, and mark its end."
  (let ((start (point)))
    (when (search-forward (concat "\"" (make-string hashes ?#)) end 'move)
      (cryo--set-syntax (- (point) hashes 1) "|"))
    (let ((after (point)))
      (goto-char start)
      (while (search-forward "\\" after t) (cryo--set-syntax (1- (point)) "."))
      (goto-char after))))

(defun cryo--end-of-formatted (end)
  "Pass the formatted text point is in, and mark its end: a text may stand in its holes."
  (let ((depth 0) (is-open t))
    (while (and is-open (re-search-forward "\\\\.\\|{{\\|[{}\"]" end 'move))
      (let ((found (match-string 0)))
        (cond
         ((and (equal found "{{") (= depth 0)))
         ((string-prefix-p "{" found) (setq depth (+ depth (length found))))
         ((equal found "}") (setq depth (max 0 (1- depth))))
         ((equal found "\"")
          (if (> depth 0)
              (cryo--set-syntax (1- (point)) ".")
            (cryo--set-syntax (1- (point)) "|")
            (setq is-open nil))))))))

(defun cryo--syntax-propertize (start end)
  (goto-char start)
  (let ((state (syntax-ppss)))
    (when (eq (nth 3 state) t)
      (goto-char (nth 8 state))
      (cond
       ((looking-back "\\_<r\\(#*\\)" (line-beginning-position))
        (let ((hashes (length (match-string 1)))) (forward-char) (cryo--end-of-raw hashes end)))
       ((looking-back "\\_<f" (line-beginning-position)) (forward-char) (cryo--end-of-formatted end))
       (t (goto-char start)))))
  (while (re-search-forward (concat "\\_<r\\(#*\\)\\(\"\\)\\|\\_<f\\(\"\\)\\|" cryo--character) end t)
    (let ((from (match-beginning 0)) (hashes (match-end 1)) (raw (match-beginning 2)) (formatted (match-beginning 3)) (to (point)))
      (unless (save-excursion (nth 8 (syntax-ppss from)))
        (cond
         (raw (cryo--set-syntax raw "|") (cryo--end-of-raw (- hashes from 1) end))
         (formatted (cryo--set-syntax formatted "|") (cryo--end-of-formatted end))
         (t (cryo--set-syntax from "|") (cryo--set-syntax (1- to) "|")))))))

;; ---- Colours ----

(defconst cryo--integer-suffix "\\(?:[iu]\\(?:8\\|16\\|32\\|64\\|128\\|size\\)\\|f32\\|f64\\)?")

(defun cryo--hole (limit)
  "Find the next hole of a formatted text before LIMIT."
  (let (found)
    (while (and (not found) (re-search-forward "{{\\|{\\([^{}\"\n]*\\)}" limit t))
      (let ((state (save-match-data (save-excursion (syntax-ppss (match-beginning 0))))))
        (setq found (and (match-beginning 1) (eq (nth 3 state) t) (eq (char-before (nth 8 state)) ?f)))))
    found))

(defconst cryo-font-lock-keywords
  `(("!\\[[^]\n]*\\]" 0 'font-lock-preprocessor-face)
    (cryo--hole 1 'default t)
    ;; A word of the language after `::' or `.' is a name like any other.
    ("\\(?:::\\|[^.]\\.\\)[ \t]*\\(default\\|from\\|type\\|module\\|import\\|namespace\\|export\\|where\\|as\\|in\\|do\\|loop\\|match\\|yield\\|new\\|delete\\|with\\|move\\|struct\\|enum\\|trait\\|union\\|function\\|macro\\)\\_>"
     1 'default)
    ("\\_<function[ \t]+\\([[:alpha:]_][[:alnum:]_]*\\)" 1 'font-lock-function-name-face)
    ("\\_<macro[ \t]+\\([[:alpha:]_][[:alnum:]_]*\\)" 1 'font-lock-function-name-face)
    ("^[ \t]*\\(with_allocator\\)[ \t]*(.*)[ \t]*{" 1 'font-lock-keyword-face)
    (,(regexp-opt '("if" "else" "match" "default" "while" "for" "in" "loop" "do" "break" "continue" "return" "yield" "await"
                    "function" "where" "as" "with" "move" "macro" "implement" "intrinsic" "new" "delete" "asm" "static_assert"
                    "struct" "union" "enum" "trait" "type" "namespace" "module" "import" "export" "from"
                    "const" "mut" "static" "volatile" "virtual" "inline" "async" "unsafe" "extern" "public" "internal" "private"
                    "sizeof" "alignof" "typeof" "this")
                  'symbols)
     . 'font-lock-keyword-face)
    (,(regexp-opt '("class" "protected" "override") 'symbols) . 'font-lock-warning-face)
    (,(regexp-opt '("true" "false" "null") 'symbols) . 'font-lock-constant-face)
    (,(regexp-opt '("void" "boolean" "char" "string" "int" "uint" "float" "double" "never" "usize" "isize" "This"
                    "i8" "i16" "i32" "i64" "i128" "u8" "u16" "u32" "u64" "u128" "f32" "f64")
                  'symbols)
     . 'font-lock-type-face)
    ("\\_<\\([[:alpha:]_][[:alnum:]_]*!\\)[ \t]*\\(?:(\\|::[ \t]*<\\)" 1 'font-lock-preprocessor-face)
    ("[#$][[:alpha:]_][[:alnum:]_]*" . 'font-lock-preprocessor-face)
    (,(let ((case-fold-search nil)) "\\_<[[:upper:]][[:upper:][:digit:]_]\\{2,\\}\\_>") . 'font-lock-constant-face)
    ("\\_<[[:upper:]][[:alnum:]_]*\\_>" . 'font-lock-type-face)
    ("\\_<\\([[:lower:]_][[:alnum:]_]*\\)[ \t]*\\(?:::[ \t]*<[^<>()\n]*>[ \t]*\\)?(" 1 'font-lock-function-call-face)
    (,(concat "\\_<\\(?:0[xX][[:xdigit:]_]+\\|0[bB][01_]+\\|0[oO][0-7_]+\\|[0-9][0-9_]*\\(?:\\.[0-9][0-9_]*\\)?\\(?:[eE][+-]?[0-9]+\\)?\\)"
              cryo--integer-suffix "\\_>")
     . 'font-lock-number-face)))

(defun cryo--syntactic-face (state)
  (cond
   ((nth 3 state) font-lock-string-face)
   ((save-excursion (goto-char (nth 8 state)) (looking-at-p "///\\|/\\*\\*[^*/]")) font-lock-doc-face)
   (t font-lock-comment-face)))

;; ---- Indentation ----

(defun cryo--open (position)
  "Where the innermost bracket opens that is open at POSITION; nil for none."
  (nth 1 (syntax-ppss position)))

(defun cryo--code ()
  "The line of point without the comment that ends it, or the spaces at its end."
  (let* ((start (line-beginning-position)) (end (line-end-position)) (state (syntax-ppss end)))
    (string-trim-right (buffer-substring-no-properties start (if (nth 4 state) (max start (nth 8 state)) end)))))

(defun cryo--to-code-before ()
  "Move to the last line above that of point that holds code; nil where none does."
  (let (found)
    (while (and (not found) (= (forward-line -1) 0))
      (setq found (not (string-blank-p (cryo--code)))))
    found))

(defun cryo--statement-indentation (position)
  "How far the first line is indented of what POSITION goes on with inside a parenthesis."
  (save-excursion
    (goto-char position)
    (forward-line 0)
    (let (open)
      (while (and (setq open (cryo--open (point))) (/= (char-after open) ?{))
        (goto-char open)
        (forward-line 0)))
    (current-indentation)))

(defun cryo--is-balanced ()
  "Whether the line of point closes each bracket it opens, and opens each it closes."
  (let ((state (parse-partial-sexp (line-beginning-position) (line-end-position))))
    (and (= (nth 0 state) 0) (>= (nth 6 state) 0))))

(defun cryo--indentation ()
  "How far the line that begins at point belongs; nil to leave it."
  (let* ((state (syntax-ppss))
         (open (nth 1 state))
         (is-block (and open (eq (char-after open) ?{)))
         (closes (looking-at-p "[ \t]*[])}]"))
         (is-label (looking-at-p "[ \t]*\\(?:public\\|private\\|internal\\)[ \t]*:\\(?:[^:]\\|$\\)"))
         (before (save-excursion (when (cryo--to-code-before) (list (point) (cryo--code) (current-indentation) (cryo--is-balanced)))))
         (code (nth 1 before)))
    (cond
     ((nth 3 state) nil)
     ((nth 4 state) (when (looking-at-p "[ \t]*\\*")
                      (save-excursion (goto-char (nth 8 state)) (1+ (current-column)))))
     ;; A line below a whole statement, or below the end of a block, is beside it.
     ((and before (not closes) (not is-label)
           (or (string-match-p "\\`[ \t]*};?\\'" code)
               (and (string-suffix-p ";" code) (nth 3 before)
                    (save-excursion
                      (goto-char (nth 0 before))
                      (and (cryo--to-code-before) (string-match-p "[;{}]\\'" (cryo--code)))))))
      (nth 2 before))
     ((and closes (not open)) 0)
     ((and open (or closes (and is-block is-label))) (cryo--statement-indentation open))
     ;; What follows a bracket on its line sets the column of the lines after it.
     ((and open (save-excursion
                  (goto-char (1+ open))
                  (skip-chars-forward " \t")
                  (and (not (eolp)) (not (looking-at-p "//\\|/\\*")) (current-column)))))
     (t
      (let ((start (if open (+ (cryo--statement-indentation open) cryo-indent-offset) 0)))
        ;; A statement that is not finished goes on further in; its next lines line up.
        (if (and before
                 (or (not open) (> (nth 0 before) open))
                 (not (looking-at-p "[ \t]*\\(?:{\\|where\\_>\\|#?else\\_>\\)"))
                 (not (string-match-p "\\(?:[;{},:]\\|=>\\|\\`[ \t]*!\\[.*\\]\\)\\'\\|\\`[ \t]*\\(?:where\\_>\\|#\\)" code)))
            (let ((first (cryo--statement-indentation (nth 0 before))))
              (if (> first start) first (+ start cryo-indent-offset)))
          start))))))

(defun cryo-indent-line ()
  "Indent the line of point by the rules of `cryo fmt'."
  (interactive)
  (let ((wanted (save-excursion (forward-line 0) (cryo--indentation))))
    (if (not wanted)
        'noindent
      (if (<= (current-column) (current-indentation))
          (indent-line-to wanted)
        (save-excursion (indent-line-to wanted))))))

;; ---- The compiler and the language server ----

(add-to-list 'compilation-error-regexp-alist-alist
             '(cryo "^\\(?:error\\|\\(warning\\)\\)\\[[A-Z][0-9]+\\]: .*\n *--> \\(.+\\):\\([0-9]+\\):\\([0-9]+\\)$" 2 3 4 (1)))
(add-to-list 'compilation-error-regexp-alist 'cryo)

(defun cryo--project (directory)
  "The Cryo project that DIRECTORY is in: the folder that holds its `cryoconfig'."
  (when-let* ((root (locate-dominating-file directory "cryoconfig"))) (cons 'transient (expand-file-name root))))

(defvar eglot-server-programs)
(with-eval-after-load 'eglot (add-to-list 'eglot-server-programs '(cryo-mode . ("cryolsp"))))

(defvar cryo--imenu
  '((nil "^[ \t]*\\(?:\\(?:public\\|private\\|internal\\|static\\|async\\|inline\\|unsafe\\|extern\\|intrinsic\\)[ \t]+\\)*function[ \t]+\\([[:alpha:]_][[:alnum:]_]*\\)" 1)
    ("Types" "^[ \t]*\\(?:\\(?:public\\|private\\|internal\\)[ \t]+\\)?type[ \t]+\\(?:\\(?:struct\\|enum\\|union\\|trait\\)[ \t]+\\)?\\([[:alpha:]_][[:alnum:]_]*\\)" 1)
    ("Macros" "^[ \t]*\\(?:\\(?:public\\|private\\|internal\\)[ \t]+\\)?macro[ \t]+\\(?:!\\[\\)?\\([[:alpha:]_][[:alnum:]_]*\\)" 1)))

;;;###autoload
(define-derived-mode cryo-mode prog-mode "Cryo"
  "Edit Cryo."
  (setq-local syntax-propertize-function #'cryo--syntax-propertize
              font-lock-defaults '(cryo-font-lock-keywords nil nil nil (font-lock-syntactic-face-function . cryo--syntactic-face))
              parse-sexp-ignore-comments t
              comment-start "// "
              comment-end ""
              comment-start-skip "\\(?://+!?\\|/\\*+\\)[ \t]*"
              indent-tabs-mode nil
              tab-width 4
              indent-line-function #'cryo-indent-line
              electric-indent-chars (append "{})]:" electric-indent-chars)
              imenu-generic-expression cryo--imenu)
  (add-hook 'project-find-functions #'cryo--project nil t)
  (unless (or (file-exists-p "Makefile") (file-exists-p "makefile")) (setq-local compile-command "cryo build")))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.cryo\\'" . cryo-mode))

(provide 'cryo-mode)
;;; cryo-mode.el ends here
