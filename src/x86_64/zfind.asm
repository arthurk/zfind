default rel                     ; x86-64: address labels RIP-relative, not via implicit ABS

; zfind, "simple search" use case only:
;   zfind [OPTIONS] [PATH] [PATTERN]
;         [--help] [--show-config] [--separator STR]
;         [--case smart|sensitive|insensitive]
;         [--gitignore | --no-gitignore] [--hidden | --no-hidden]
;         [--exclude-name NAME] [--exclude-type TYPE] [--limit N|none]
;         [--depth RANGE]
;         [--type TYPE] [--color auto|always|never] [--quote auto|always|never]
;         [--jsonl] [--stats] [--absolute | --relative]
;         [--config PATH | --no-config] [--path DIR] [--]
; PATH is an optional starting directory and must come before PATTERN. Without
; --path, a lone positional token containing '/' or the exact tokens . and ..
; is an automatic path candidate: if it opens as a directory it is the root,
; and ENOENT/ENOTDIR turn it back into a pattern. With two positionals the
; first token is always the root and must open as a directory; the second is
; the pattern. More than two positional tokens are an error. --path DIR (or
; --path=DIR) selects the root explicitly, never falls back, rejects repeats
; and an empty value, and accepts a literal pattern after it. Options and --
; must precede all positionals. The selected root is opened with
; O_DIRECTORY and followed if it is a symlink, before traversal and before the
; --limit 0 exit, and its descriptor is consumed by the root worker; open and
; read failures are errors. Its display spelling is kept (redundant trailing
; '/' removed, '/' kept) and the root itself is never printed. --type,
; --no-hidden and --exclude-name apply to descendants only. --absolute
; prefixes that display spelling with getcwd(2), the physical path as pwd -P
; reports it, keeping the spelling verbatim after the prefix: "." adds
; nothing, a leading "./" is dropped, ".." and a symlinked PATH are not
; resolved. An absolute PATH already prints absolute paths, so --absolute
; changes nothing there. --relative, the default, keeps the spelling alone;
; the two flags conflict within one source and the command line overrides the
; config file.
; PATTERN is a literal substring (case-insensitive unless it contains A-Z,
; "smart case"); regex and glob syntax are not implemented.
; Every entry is searched, including hidden names and dot-directories like
; .git and .jj. --hidden states the default explicitly; --no-hidden skips
; them. The two options conflict. --no-gitignore states the default (no
; .gitignore rules, .git and .jj not pruned) explicitly; --gitignore applies
; .gitignore rules and prunes both metadata dirs. Without a selected path it
; activates only when cwd contains .git or .jj and does not walk ancestors.
; With a selected path it resolves the opened root through /proc/self/fd,
; walks up to the nearest .git directory, .git file or .jj directory, loads
; ancestor .gitignore files parent-to-child, checks the root against them,
; then loads the root's own .gitignore for its descendants. A selected root
; at or below .git/.jj is pruned. Matching uses a separate repository-relative
; path, so a symlink root keeps its display spelling while rules match its
; physical location. The two options conflict. With the flag, .git and .jj
; entries are pruned - never printed, never walked - because neither git nor
; jujutsu tracks anything under them. --no-gitignore leaves them as ordinary
; hidden entries. The pattern is matched against the name only. A .gitignore
; larger than 65535 bytes or with more than 1024 rule patterns is an error
; naming the file and the run exits 1.
; --exclude-name NAME is repeatable. It removes entries by exact basename,
; bytewise and case-sensitively, before the type/pattern prefilter and
; arena_put; a matching directory is pruned. Explicit exclusions override
; .gitignore rules, but .gitignore detection and rule loading still happen
; when the .gitignore entry itself is excluded.
; --type TYPE is repeatable and selects regular files (f, file), real
; directories (d, dir, directory), symlinks (l, symlink) and definitively
; broken symlinks (broken). The values are independent categories and their
; union is selected: f never matches a symlink, d never matches a link to a
; directory, l matches every symlink whatever its target, and broken matches
; only the subset whose target resolution failed with ENOENT, ENOTDIR, ELOOP
; or ENAMETOOLONG; any other failure is indeterminate and matches broken
; nowhere. Links to special files match l but no other value. Links are never
; descended into and never printed with a trailing slash, whatever the
; selection.
; --exclude-type TYPE is repeatable, accepts the same values, and subtracts
; the union of its categories from the inclusion result. Both options match
; exactly the same entries for the same value: --exclude-type f keeps links to
; files because f is about real regular files only. Unlike --exclude-name,
; --exclude-type never prunes traversal: an excluded directory is still walked
; and its children still printed. The same canonical category in --type and
; --exclude-type is a usage error, whatever spelling each uses; overlapping
; categories such as l and broken are not. Use -- before a PATTERN that starts
; with -.
; Settings may also come from a config file: --config PATH, else
; $XDG_CONFIG_HOME/zfind/config (non-empty absolute path), else
; $HOME/.config/zfind/config. --no-config reads none. The file is one option per
; line (--name, --name=value or --name value, # comment lines, matching quotes
; around a value) and is read by the same parser as the command line
; (parse_args), so each line is checked exactly like its flag. --help,
; --show-config, --config, --no-config, --stats, --path and "--" are
; command-line only, and a positional PATH or PATTERN is rejected in the file.
; --show-config prints the resolved configuration to stdout, then exits 0
; without traversing the filesystem: the source header, then every option,
; with built-in defaults commented out and settings you supplied uncommented,
; so the output is valid config syntax and can be redirected into a config
; file. A value the file rejects (--color always, --quote always) prints as a
; comment with a note.
; The layers are the built-in defaults, then the file, then the command line:
; a mode (hidden, gitignore) set on the command line replaces the file's, a
; scalar (--separator, --limit, --case) is overwritten, a command-line --type
; replaces the file's whole set, and --exclude-name and --exclude-type
; accumulate.
; Opposing hidden or gitignore modes within one source are an error. A missing
; default file is normal; anything else wrong with the file stops zfind before
; the walk, and the error names the file and line.
; --color auto|always|never controls ANSI styling of results: directories are
; cyan, matching basename bytes are bold+reverse, everything else is default.
; auto (the default) colors only a terminal with NO_COLOR unset or empty and
; TERM set and not "dumb"; the mode is resolved once before the walk. The
; config file may say auto or never, never always: a silent global default
; must not put escapes into every pipe.
; --quote auto|always|never shell-quotes each result so that a pasted path is
; one argument: auto (the default) quotes when stdout is a terminal, always
; quotes unconditionally, never prints literally. The last --quote wins.
; Only the TCGETS test on stdout decides auto; NO_COLOR, TERM=dumb and an
; unset TERM are about color and change nothing here, so a pipe sees the
; bytes it saw before. A path is wrapped only when it holds a byte outside
; the bare set A-Z a-z 0-9 . _ + / , : @ % - and every byte >= 0x80, or when
; its first byte is '-': quoting does not stop option parsing, the spelling
; is not rewritten to ./, and -- is the answer. With none of " $ ` ! \ in the
; path it is wrapped in " and nothing inside is escaped; otherwise it is
; wrapped in ' and each ' is written as '\''. The wrapper and a directory's
; trailing '/' are inside the quotes; the separator never is. With --color
; the quotes sit outside the styled runs and a ' inside a highlighted match
; expands inside its span. --limit frames measure the quoted length.
; shortcut: no regex/glob, and none of the ignore sources beyond .gitignore
;   in the walked tree and, for a selected path, its ancestors up to the
;   nearest repository (no global gitignore, no .ignore, no [] or \ in
;   patterns); add use-case by use-case.
;
; The walk is parallel.  Output is an explicit tree of groups.  A group's
; items are ordered text records and child groups; the writer walks that tree
; depth-first, left-to-right, so the single-threaded byte order is reproduced
; exactly while producers run ahead.  A global LIFO stack holds groups that are
; ready to run; any worker may claim one.  The root group is the dispatcher: it
; pre-scans a wide level, creates and pushes every child group, then links them
; in sorted order.  A group whose root was narrow enough may split again; for a
; very wide root, child groups walk their subtrees inline so the parent-fd
; relative-open optimisation is not lost to thousands of short groups.
; Directories with at least RANGE_MIN entries are copied into contiguous sort
; slices, one group per slice, which also covers huge all-files directories
; such as /nix/store/.links.
;
; Memory is bounded two ways.  Names, sort tables and ignore rules live in a
; per-thread scratch region with stack discipline: walk_dir puts the scratch top
; back when it returns, so a directory's entries die with its frame.  Output
; blocks go back to the thread that made them as soon as the writer has written
; them; a producer more than BLK_LIMIT blocks ahead waits, except the record the
; writer is on, so backpressure cannot deadlock.  Records, groups, paths,
; ignore-chain nodes and range copies are arena-backed and never freed; the
; block limit and SPLIT_CAP are the bounded-memory knobs.
; shortcut: wide splitting starts at the root; if that first level has more
;   than NESTED_WIDTH_MAX children, child groups do not split again.  This
;   keeps /nix/store at one group per package while a small repo can still
;   split deeper.  A directory with an enormous number of entries uses range
;   slices instead of one group per child.
; shortcut: the writer streams the record it is on as it grows (polling every
;   5 ms for new lines) but an unfinished record further ahead is not written
;   until it is the current one, which is what keeps the order exact.
;
; --limit N is enforced by the writer alone; with no limit (the default, or
; --limit none) none of the machinery below runs. While a limit is active,
; print_entry frames each result with a two-byte payload length inside its
; output block; a frame never spans blocks and BLK_USED is published only after
; a whole frame. out_put strips the headers, copies exactly N payloads to
; stdout and exit_groups after the Nth. Result counting is exact for every
; separator and independent of block, record, group and worker boundaries: a
; limited run is the unlimited DFS byte stream truncated after the Nth result.
; No stop flag is needed. Workers that ran ahead of the writer die with the
; process.
;
; --jsonl prints one JSON object per result: {"path":"...","type":"..."} with
; exactly those two keys in that order, followed by a single newline. The path
; is the ordinary printed path (--absolute and the root spelling apply) with no
; trailing '/' for directories; type is file, dir, symlink or other. A path
; byte is escaped as JSON requires, well-formed UTF-8 passes through, and each
; byte of an invalid sequence becomes U+FFFD, so every line is valid JSON.
; --color and --quote are off in this mode and the separator must be exactly
; one newline. The payload is measured before a block is chosen, so --limit
; output stays an exact byte prefix.
;
; --stats prints a fixed counter block to stderr after the search, leaving
; stdout and the exit code unchanged. Every encountered entry gets exactly one
; disposition, so a completed traversal closes:
;   encountered = emitted + pattern + type + gitignore + hidden + exclude-name
;               + metadata + depth + path-too-long
; symlinks not followed and unreadable dirs are informational and outside the
; identity. Every counter is printed even when zero, in fixed order. A numeric
; --limit that is reached prints only the header, emitted and the stopped
; completion, because the writer kills the workers mid-flight; --limit 0 is the
; same with emitted 0 and wins over --depth=..0, which otherwise prints the
; complete all-zero block. Counters are per-thread TSTATE increments, summed by
; the main thread after emit_main returns (no atomics: every increment precedes
; its group's mark_done). The fd-2 write is best effort: a failed write changes
; neither stdout nor the exit code. --stats is command-line only; a config line
; is rejected like --jsonl, and --show-config prints a note for it.
; shortcut: an error raised by a worker that ran ahead of the writer (tree or
;   directory too large) still exits 1, so a capped run on a tree that triggers
;   one may exit 0 or 1 depending on timing.
;
; --depth RANGE bounds the descendant levels printed and walked. A depth is the
; number of directory edges below the selected root: the root is 0, its direct
; children are 1, and so on; the root itself is never printed. RANGE is ..MAX
; (depths 0 through MAX), MIN..MAX, MIN.. (MIN and deeper), N (a bare depth,
; exactly ..N) or all (no bound, the default); --depth RANGE and --depth=RANGE
; are equivalent. Bounds are inclusive. The lower bound filters output only:
; shallower directories are still walked to reach it. The upper bound prunes
; traversal: a directory at MAX is printed (subject to every other filter) but
; never opened, so nothing past it is enumerated. ..0 validates the starting
; path, then exits 0 without enumerating it; 0..0 is valid and prints nothing.
; A bare N is always a maximum, never a minimum. A missing value, a negative or
; overflowing endpoint, malformed ranges and MIN > MAX are usage errors; all is
; lowercase. The value is a scalar: the last --depth wins, a config-file value
; applies before the command line, and --depth=all cancels a configured bound.
;
; Requires an x86-64-v3 CPU.

; Linux x86-64 syscall numbers
%define SYS_read              0
%define SYS_write             1
%define SYS_close             3
%define SYS_mmap              9
%define SYS_ioctl             16
%define SYS_clone             56
%define SYS_exit              60
%define SYS_getcwd            79
%define SYS_readlink          89
%define SYS_getrlimit         97
%define SYS_futex             202
%define SYS_sched_getaffinity 204
%define SYS_getdents64        217
%define SYS_exit_group        231
%define SYS_openat            257
%define SYS_newfstatat        262

%define AT_FDCWD    -100
%define PATH_MAX    4096
%define NAME_MAX    255               ; longest component Linux accepts
%define SEP_MAX     64                ; decoded --separator bytes
%define EXCL_MAX    64                ; unique --exclude-name values
%define CFG_MAX     65536             ; config file bytes; a larger file is an error
%define ENT_BUF     32768
%define PAT_BUF     4096             ; longest d_name the dirent model allows;
                                    ;   also the size of the padded pattern copy
%macro LAST_BATCH 0                 ; rax = bytes returned -> r13d = 1 if that was all
%ifndef NO_EOF_SHORTCUT
    ; A local filesystem fills the buffer until the next entry does not fit. A
    ; batch that left room for the largest possible entry therefore ended the
    ; directory, and the getdents64 that would only return 0 can be skipped.
    ; (NFS and FUSE may return short batches: build with -DNO_EOF_SHORTCUT.)
    xor r13d, r13d
    cmp rax, ENT_BUF - DIRENT_MAX
    setbe r13b
%else
    xor r13d, r13d
%endif
%endmacro
%define DIRENT_MAX  4128             ; room a getdents64 batch must have left to
                                     ;   prove it was the last: any d_name up
                                     ;   to 4096 bytes fits
%define IGBUF_SZ    65536            ; .gitignore read buffer; a file larger
                                      ;   than 65535 bytes is an error
%define IG_MAX      1024             ; rules per ignore file; a 1025th is an
                                      ;   error
%define ARENA_SZ    (1 << 30)        ; records, groups, output blocks: one mmap
                                      ;   (chunks are handed out on demand,
                                      ;    pages fault in on use)
%ifndef SCRATCH_SZ
%define SCRATCH_SZ  (1 << 29)        ; per thread: names, sort table, rules
%endif
                                      ;   (halved at startup if the kernel
                                      ;    refuses the whole mapping)
%define CHUNK       (1 << 20)        ; arena reservation granularity
%define STACK_SZ    (1 << 20)        ; one worker stack
%define MAX_THREADS 16
%ifndef BLK_SZ
%define BLK_SZ      65536            ; one output block, header included; a
                                     ;   quoted and colored result can be
                                     ;   ~56 KiB
%endif
%ifndef BLK_LIMIT
%define BLK_LIMIT   3456             ; blocks in flight before producers wait
                                     ;   (~216 MiB, the old memory budget)
%endif
%define BLK_HDR     32
%define FD_KEEP_MAX  64               ; directories one thread keeps open while recursing
%define SORT_RUN    16               ; insertion-sort runs this long, merge above
%define BLK_DATA    (BLK_SZ - BLK_HDR)
; Worst case: every path byte is its own match run (ESC[1;7m + byte +
; ESC[0m = 11 bytes) and, when the byte is an apostrophe in the single-quote
; branch, four bytes instead of one inside that run: 14. The 2 is the pair of
; quote bytes that wrap the path, the trailing '/' is covered by the per-byte
; factor, and the u16 frame header used by --limit is the last +2. A frame
; never spans blocks.
%if 14 * (PATH_MAX + 1) + 2 + SEP_MAX + 2 > BLK_DATA
    %error "a quoted result frame must fit in one block"
%endif
%if 14 * (PATH_MAX + 1) + 2 + SEP_MAX + 2 > 0xffff
    %error "a quoted result frame must fit the u16 --limit header"
%endif
%define BLK_NEXT    0                ; next block of the record / free-list link
%define BLK_USED    8                ; bytes of data written so far
%define BLK_OWNER   16               ; thread that gets it back
%define OUT_SZ      (1 << 16)
%define CLONE_FLAGS  0x50f00         ; VM|FS|FILES|SIGHAND|THREAD|SYSVSEM
%define FUTEX_WAIT_PRIV 128          ; FUTEX_WAIT | FUTEX_PRIVATE_FLAG
%define FUTEX_WAKE_PRIV 129
%define WAKE_ALL    0x7fffffff

%define F_NEG       1                ; ignore rule flags
%define F_DIR       2
%define F_ANCHOR    4

; d_type values as dirent.h reports them; res_type is a bitset whose bit
; index is the d_type value, so TYPE_* (not the values) are its masks
%define DT_UNKNOWN  0
%define DT_DIR      4
%define DT_REG      8
%define DT_LNK      10
%define DT_BIT(n)   (1 << (n))
%define TYPE_F      DT_BIT(DT_REG)
%define TYPE_D      DT_BIT(DT_DIR)
%define TYPE_L      DT_BIT(DT_LNK)
%define DT_B        11                ; not a d_type: the broken-symlink subset
%define TYPE_B      DT_BIT(DT_B)

; per-thread state; one instance per worker plus the main thread's, all from
; one mmap. r14 points at the caller's instance in every function that uses it.
struc TSTATE
  .path_buf:  resb PATH_MAX         ; display path relative to cwd (or the
                                    ;   supplied starting path spelling)
  .ign_buf:   resb PATH_MAX         ; repository-relative ignore match path
  .ig_path:   resb PATH_MAX + 16    ; scratch: a directory plus "/.gitignore"
  .statbuf:   resb 144
  .ent_buf:   resb ENT_BUF          ; one getdents64 batch
  .igbuf:     resb IGBUF_SZ         ; one buffer per thread: load_ignore never
                                    ;   re-enters, it reads and parses one file
  .ig_rules:  resb 32 * IG_MAX      ; this level's rules (parsing scratch)
  alignb 64
  .id:        resq 1                ; thread number: owner of the blocks it makes
  .my_base:   resq 1                ; arena chunk reservations
  .my_top:    resq 1
  .my_end:    resq 1
  .sc_top:    resq 1                ; scratch bump pointer; walk_dir restores it
  .sc_end:    resq 1
  .path_len:  resq 1
  .ign_len:   resq 1                ; current directory's ignore match path length
  .ign_entry: resq 1                ; current entry's ignore match path length
  .ig_prefix: resq 1                ; prefix length for rules of the file being read
  .f_deep:    resq 1                ; depth of the entries this frame is walking
  .ig_nrules: resq 1
  .ig_chain:  resq 1                ; ancestor rules, innermost node first
  .cur_task:  resq 1                ; record we append lines to
  .cur_blk:   resq 1                ; its last block
  .cur_grp:   resq 1                ; group whose item list we append to
  .no_split:  resq 1                ; 1 = this walk must not wide-split
  .tab_ptr:   resq 1                ; {key, name} table (16 bytes each) of the current dir
  .tab_n:     resq 1
  .tab_cap:   resq 1
  .blk_free:  resq 1                ; blocks the writer gave back to us
  .parent_fd: resq 1                ; handed to the next walk_dir: open relative to it (-1: by path)
  .child_name: resq 1               ; ... the entry name to open there
  .st_enc:    resq 1                ; --stats: encountered dirent names
  .st_emit:   resq 1                ; --stats: results written to stdout
  .st_pat:    resq 1                ; --stats: rejected by PATTERN
  .st_type:   resq 1                ; --stats: rejected by --type/--exclude-type
  .st_ig:     resq 1                ; --stats: rejected by an ignore rule
  .st_hid:    resq 1                ; --stats: rejected by --no-hidden
  .st_excl:   resq 1                ; --stats: rejected by --exclude-name
  .st_meta:   resq 1                ; --stats: .git/.jj pruned by --gitignore
  .st_depth:  resq 1                ; --stats: matched, below the --depth lower bound
  .st_long:   resq 1                ; --stats: path would exceed PATH_MAX
  .st_sym:    resq 1                ; --stats: DT_LNK entries not followed
  .st_unread: resq 1                ; --stats: child directories not opened
endstruc
%define path_buf   TSTATE.path_buf
%define statbuf    TSTATE.statbuf
%define ent_buf    TSTATE.ent_buf
%define igbuf      TSTATE.igbuf
%define ig_rules   TSTATE.ig_rules
%define path_len   TSTATE.path_len
%define ign_buf    TSTATE.ign_buf
%define ign_len    TSTATE.ign_len
%define ign_entry  TSTATE.ign_entry
%define ig_prefix  TSTATE.ig_prefix
%define f_deep     TSTATE.f_deep
%define ig_nrules  TSTATE.ig_nrules
%define ig_chain   TSTATE.ig_chain
%define cur_task   TSTATE.cur_task
%define cur_blk    TSTATE.cur_blk
%define cur_grp    TSTATE.cur_grp

%define TSTATE_STRIDE ((TSTATE_size + 63) & ~63)

; record (arena): one unit of output.  It holds a chain of output blocks and
; is linked into its owning group before the first block is requested.
%define REC_HEAD     0               ; first output block (0 until there is output)
%define REC_DONE     8               ; dword, set after the last block is final
%define REC_NEXT    16               ; tagged next item in the owning group
%define REC_SZ      32
; group (arena): one node of the output tree and one unit of work
%define GRP_WORK_NEXT  0             ; LIFO work-stack link
%define GRP_ITEM_NEXT  8             ; tagged next item in the parent's list
%define GRP_STATE     16              ; dword: 0 NEW, 1 RUNNING, 2 DONE
%define GRP_KIND      20              ; dword: 0 directory, 1 range
%define GRP_FIRST     24              ; tagged first item (0 = none)
%define GRP_LAST      32              ; tagged last item (producer-private)
%define GRP_PATH      40              ; arena path; empty root uses 0
%define GRP_PATHLEN   48
%define GRP_CHAIN     56              ; arena ignore chain
%define GRP_TAB       64              ; range: copied {key,name} table
%define GRP_NAMES     72              ; range: copied name records
%define GRP_N         80              ; range: table entries
%define GRP_IGNPATH   88              ; arena repository-relative ignore path
%define GRP_IGNLEN    96
; directory groups: the directory's depth; range groups: the depth of its
;   entries. f_deep is installed from this when the group runs.
%define GRP_DEPTH     104
%define GRP_SZ        112
%define GRP_NEW       0
%define GRP_RUNNING   1
%define GRP_DONE      2
%define GRP_DIR       0
%define GRP_RANGE     1
%define GRP_TAG       1
%define EMIT_STACK_MAX 8192
%ifndef RANGE_MIN
%define RANGE_MIN     (1 << 17)        ; test builds lower it to reach walk_range
%endif
%ifndef SPLIT_CAP
%define SPLIT_CAP     8192             ; upper bound on wide-split groups
%endif
%define NESTED_WIDTH_MAX 20           ; wider root: child groups do not split again
%ifndef CHUNK_MIN
%define CHUNK_MIN     (1 << 11)        ; test builds lower it with RANGE_MIN
%endif
%define MAX_RANGE_CHUNKS 128
; ignore-rule chain node (arena)
%define NODE_RULES  0
%define NODE_PARENT 8
%define NODE_NRULES 16
%define NODE_SZ     24

section .rodata
    dot         db '.', 0
    gitname     db '.git', 0
    jjname      db '.jj', 0
    igname      db '.gitignore', 0
    e_arg       db "zfind: unexpected argument", 10
    e_arg_e:
    e_path_missing db "zfind: missing value after --path", 10
    e_path_missing_e:
    e_path_empty db "zfind: --path requires a non-empty value", 10
    e_path_empty_e:
    e_path_repeat db "zfind: --path may only be specified once", 10
    e_path_repeat_e:
    e_path_resolve db "zfind: cannot resolve starting path for --gitignore", 10
    e_path_resolve_e:
    e_unexp_arg db "zfind: unexpected argument '"
    e_unexp_arg_e:
    e_start_path db "zfind: starting path '"
    e_start_path_e:
    e_start_path_mid db " starting path '"
    e_start_path_mid_e:
    e_not_exist db "does not exist"
    e_not_exist_e:
    e_not_dir   db "is not a directory"
    e_not_dir_e:
    e_too_long  db "is too long"
    e_too_long_e:
    e_cannot_open db "zfind: cannot open"
    e_cannot_open_e:
    e_cannot_read db "zfind: cannot read"
    e_cannot_read_e:
    proc_fd     db "/proc/self/fd/", 0
    errno_e_perm db "EPERM"
    errno_e_perm_e:
    errno_e_noent db "ENOENT"
    errno_e_noent_e:
    errno_e_io  db "EIO"
    errno_e_io_e:
    errno_e_badf db "EBADF"
    errno_e_badf_e:
    errno_e_acces db "EACCES"
    errno_e_acces_e:
    errno_e_fault db "EFAULT"
    errno_e_fault_e:
    errno_e_mfile db "EMFILE"
    errno_e_mfile_e:
    errno_e_nfile db "ENFILE"
    errno_e_nfile_e:
    errno_e_notdir db "ENOTDIR"
    errno_e_notdir_e:
    errno_e_nodev db "ENODEV"
    errno_e_nodev_e:
    errno_e_inval db "EINVAL"
    errno_e_inval_e:
    errno_e_nomem db "ENOMEM"
    errno_e_nomem_e:
    errno_e_loop db "ELOOP"
    errno_e_loop_e:
    errno_e_nametoolong db "ENAMETOOLONG"
    errno_e_nametoolong_e:
    errno_e_overflow db "EOVERFLOW"
    errno_e_overflow_e:
    errno_e_stale db "ESTALE"
    errno_e_stale_e:
    errno_e_unknown db "EUNKNOWN"
    errno_e_unknown_e:
    align 8
    errno_table:
    dq errno_e_perm
    dd 1, errno_e_perm_e - errno_e_perm
    dq errno_e_noent
    dd 2, errno_e_noent_e - errno_e_noent
    dq errno_e_io
    dd 5, errno_e_io_e - errno_e_io
    dq errno_e_badf
    dd 9, errno_e_badf_e - errno_e_badf
    dq errno_e_acces
    dd 13, errno_e_acces_e - errno_e_acces
    dq errno_e_fault
    dd 14, errno_e_fault_e - errno_e_fault
    dq errno_e_nfile
    dd 23, errno_e_nfile_e - errno_e_nfile
    dq errno_e_mfile
    dd 24, errno_e_mfile_e - errno_e_mfile
    dq errno_e_notdir
    dd 20, errno_e_notdir_e - errno_e_notdir
    dq errno_e_nodev
    dd 19, errno_e_nodev_e - errno_e_nodev
    dq errno_e_inval
    dd 22, errno_e_inval_e - errno_e_inval
    dq errno_e_nomem
    dd 12, errno_e_nomem_e - errno_e_nomem
    dq errno_e_loop
    dd 40, errno_e_loop_e - errno_e_loop
    dq errno_e_nametoolong
    dd 36, errno_e_nametoolong_e - errno_e_nametoolong
    dq errno_e_overflow
    dd 75, errno_e_overflow_e - errno_e_overflow
    dq errno_e_stale
    dd 116, errno_e_stale_e - errno_e_stale
    errno_table_end:
    e_limit     db "zfind: invalid limit (expected a whole number or none)", 10
    e_limit_e:
    e_depth     db "zfind: invalid depth (expected ..MAX, MIN..MAX, MIN.., N or all)", 10
    e_depth_e:
    e_depth_missing db "zfind: missing value for --depth", 10
    e_depth_missing_e:
    e_type      db "zfind: expected f, file, d, dir, directory, l, symlink or broken after --type", 10
    e_type_e:
    e_xtype     db "zfind: expected f, file, d, dir, directory, l, symlink or broken after --exclude-type", 10
    e_xtype_e:
    e_conflict  db "zfind: cannot combine --type and --exclude-type for the same type category", 10
    e_conflict_e:
    e_flag      db "zfind: unknown option", 10
    e_flag_e:
    e_write     db "zfind: write error", 10
    e_write_e:
    e_big       db "zfind: tree too large", 10
    e_big_e:
    e_scratch   db "zfind: directory too large", 10
    e_scratch_e:
    e_name_len  db "zfind: internal: directory entry name too long", 10
    e_name_len_e:
    e_ig_big    db "zfind: ignore file too large (max 65535 bytes): '"
    e_ig_big_e:
    e_ig_many   db "zfind: ignore file has too many rules (max 1024): '"
    e_ig_many_e:
    e_case      db "zfind: expected smart, sensitive or insensitive after --case", 10
    e_case_e:
    e_hid       db "zfind: cannot combine --hidden and --no-hidden", 10
    e_hid_e:
    e_ig        db "zfind: cannot combine --gitignore and --no-gitignore", 10
    e_ig_e:
    e_abs       db "zfind: cannot combine --absolute and --relative", 10
    e_abs_e:
    e_sep_missing db "zfind: missing value for --separator", 10
    e_sep_missing_e:
    e_sep_empty db "zfind: empty separator", 10
    e_sep_empty_e:
    e_sep_escape db "zfind: unknown escape sequence in separator", 10
    e_sep_escape_e:
    e_sep_incomplete db "zfind: incomplete escape sequence in separator", 10
    e_sep_incomplete_e:
    e_sep_long  db "zfind: separator too long (max 64 bytes)", 10
    e_sep_long_e:
    e_jsonl_sep db "zfind: cannot combine --jsonl and --separator", 10
    e_jsonl_sep_e:
    e_excl_missing db "zfind: missing value for --exclude-name", 10
    e_excl_missing_e:
    e_excl_empty db "zfind: empty name for --exclude-name", 10
    e_excl_empty_e:
    e_excl_slash db "zfind: --exclude-name matches basenames only; '/' is not allowed", 10
    e_excl_slash_e:
    e_excl_full db "zfind: too many --exclude-name values (max 64)", 10
    e_excl_full_e:
    e_cfg_missing db "zfind: missing value for --config", 10
    e_cfg_missing_e:
    e_cfg_comb  db "zfind: cannot combine --config and --no-config", 10
    e_cfg_comb_e:
    e_cfg_read  db "zfind: cannot read config file", 10
    e_cfg_read_e:
    e_cfg_big   db "zfind: config file too large (max 65536 bytes)", 10
    e_cfg_big_e:
    e_cfg_nul   db "zfind: NUL byte in config file", 10
    e_cfg_nul_e:
    e_cfg_notopt db "zfind: config lines must be long options", 10
    e_cfg_notopt_e:
    e_cfg_cli   db "zfind: option not allowed in a config file", 10
    e_cfg_cli_e:
    e_cfg_quote db "zfind: malformed quotes in config value", 10
    e_cfg_quote_e:
    e_cfg_path  db "zfind: config path too long", 10
    e_cfg_path_e:
    e_color     db "zfind: expected auto, always or never after --color", 10
    e_color_e:
    e_color_cfg db "zfind: --color always is not allowed in the config file (use auto or never)", 10
    e_color_cfg_e:
    e_quote     db "zfind: expected auto, always or never after --quote", 10
    e_quote_e:
    e_quote_cfg db "zfind: --quote always is not allowed in the config file (use auto or never)", 10
    e_quote_cfg_e:
    e_pfx       db "zfind: "          ; 7 bytes: every message starts with it
    h_long      db "--help", 0
    case_long   db "--case", 0
    case_eq     db "--case=", 0      ; 7 bytes of prefix
    v_smart     db "smart", 0
    v_sens      db "sensitive", 0
    v_insens    db "insensitive", 0
    l_long      db "--limit", 0
    l_eq        db "--limit=", 0     ; 8 bytes of prefix
    depth_long  db "--depth", 0
    depth_eq    db "--depth=", 0     ; 8 bytes of prefix
    v_all       db "all", 0
    sep_long    db "--separator", 0
    sep_eq      db "--separator=", 0 ; 12 bytes of prefix
    excl_long   db "--exclude-name", 0
    excl_eq     db "--exclude-name=", 0 ; 15 bytes of prefix
    t_long      db "--type", 0
    t_eq        db "--type=", 0      ; 7 bytes of prefix
    xt_long     db "--exclude-type", 0
    xt_eq       db "--exclude-type=", 0 ; 15 bytes of prefix
    g_long      db "--gitignore", 0
    nog_long    db "--no-gitignore", 0
    hidden_long db "--hidden", 0
    no_long     db "--no-hidden", 0
    abs_long    db "--absolute", 0
    jsonl_long  db "--jsonl", 0
    stats_long  db "--stats", 0
    rel_long    db "--relative", 0
    path_long   db "--path", 0
    path_eq     db "--path=", 0      ; 7 bytes of prefix
    cfg_long    db "--config", 0
    cfg_eq      db "--config=", 0    ; 9 bytes of prefix
    nocfg_long  db "--no-config", 0
    showcfg_long db "--show-config", 0
    sc_hdr_pfx   db "# Configuration source: ", 0
    sc_hdr_none  db "none (built-in defaults)", 10, 0
    sc_hdr_nocfg db "none (--no-config)", 10, 0
    sc_hdr_legend db "# Commented-out lines are built-in defaults; uncommented lines are set by you", 10, 10, 0
    sc_def_pfx   db "# ", 0
    sc_case_smart db "--case=smart", 10, 0
    sc_case_sens db "--case=sensitive", 10, 0
    sc_case_insens db "--case=insensitive", 10, 0
    sc_col_auto  db "--color=auto", 10, 0
    sc_col_always_note db "# --color=always (command line only, not allowed in a config file)", 10, 0
    sc_col_never db "--color=never", 10, 0
    sc_lim_pfx   db "--limit=", 0
    sc_lim_none  db "--limit=none", 10, 0
    sc_quote_auto db "--quote=auto", 10, 0
    sc_quote_always_note db "# --quote=always (command line only, not allowed in a config file)", 10, 0
    sc_jsonl_note db "# --jsonl (command line only, not allowed in a config file)", 10, 0
    sc_stats_note db "# --stats (command line only, not allowed in a config file)", 10, 0
; --stats block: a prefix per counter, the record of which TSTATE counter it
; sums, and the two completion lines. Every counter is printed, zero included.
    s_hdr       db "zfind: stats", 10, 0
    s_enc       db "  encountered: ", 0
    s_emit      db "  emitted: ", 0
    s_pat       db "  filtered pattern: ", 0
    s_type      db "  filtered type: ", 0
    s_ig        db "  filtered gitignore: ", 0
    s_hid       db "  filtered hidden: ", 0
    s_excl      db "  filtered exclude-name: ", 0
    s_meta      db "  filtered metadata: ", 0
    s_depth     db "  filtered depth: ", 0
    s_long      db "  filtered path-too-long: ", 0
    s_sym       db "  symlinks not followed: ", 0
    s_unread    db "  unreadable dirs: ", 0
    s_complete  db "  completion: complete", 10, 0
    s_nl        db 10, 0
    s_stopped   db 10, "  completion: stopped (result limit reached)", 10, 0
    align 8
    stats_fields:                       ; prefix, offset into stats_totals
        dq s_enc,   0
        dq s_emit,  8
        dq s_pat,   16
        dq s_type,  24
        dq s_ig,    32
        dq s_hid,   40
        dq s_excl,  48
        dq s_meta,  56
        dq s_depth, 64
        dq s_long,  72
        dq s_sym,   80
        dq s_unread, 88
    sc_quote_never db "--quote=never", 10, 0
    sc_sep_pfx   db "--separator=", 0
    sc_hid       db "--hidden", 10, 0
    sc_nohid     db "--no-hidden", 10, 0
    sc_git       db "--gitignore", 10, 0
    sc_nogit     db "--no-gitignore", 10, 0
    sc_abs       db "--absolute", 10, 0
    sc_rel       db "--relative", 10, 0
    sc_type_pfx  db "--type=", 0
    sc_xtype_pfx db "--exclude-type=", 0
    sc_xname_pfx db "--exclude-name=", 0
    color_long  db "--color", 0
    color_eq    db "--color=", 0     ; 8 bytes of prefix
    quote_long  db "--quote", 0
    quote_eq    db "--quote=", 0     ; 8 bytes of prefix
    val_auto    db "auto", 0
    val_always  db "always", 0
    val_never   db "never", 0
    tv_f        db "f", 0
    tv_file     db "file", 0
    tv_d        db "d", 0
    tv_dir      db "dir", 0
    tv_dir_long db "directory", 0
    tv_l        db "l", 0
    tv_symlink  db "symlink", 0
    tv_broken   db "broken", 0
    v_none      db "none", 0
    env_no_color db "NO_COLOR=", 0   ; 9 bytes of prefix
    env_term    db "TERM=", 0        ; 5 bytes of prefix
    seq_cyan    db 27, '[', '3', '6', 'm'   ; 5 bytes
    seq_match   db 27, '[', '1', ';', '7', 'm' ; 6 bytes
    seq_reset   db 27, '[', '0', 'm'        ; 4 bytes
    slash       db '/'
    json_prefix db '{"path":"'
    json_mid    db '","type":"'
    json_suffix db '"}'
    json_file   db "file"
    json_dir    db "dir"
    json_symlink db "symlink"
    json_other  db "other"
    q_apos_tail db 92, 39, 39           ; \'' : the rest of '\'' after its '
    dd_long     db "--", 0
    env_xdg     db "XDG_CONFIG_HOME=", 0   ; 16 bytes of prefix
    env_home    db "HOME=", 0              ; 5 bytes of prefix
    cfg_sfx_xdg db "/zfind/config", 0
    cfg_sfx_xdg_e:
    cfg_sfx_home db "/.config/zfind/config", 0
    cfg_sfx_home_e:
    help_msg    db "usage: zfind [OPTIONS] [PATH] [PATTERN]", 10
               db "  options: [--help] [--show-config] [--separator STR]", 10
               db "             [--case smart|sensitive|insensitive]", 10
               db "             [--gitignore | --no-gitignore] [--hidden | --no-hidden]", 10
               db "             [--exclude-name NAME]... [--exclude-type TYPE]", 10
               db "             [--limit N|none] [--type TYPE] [--depth RANGE]", 10
               db "             [--color auto|always|never] [--quote auto|always|never]", 10
               db "             [--jsonl] [--stats] [--absolute | --relative]", 10
               db "             [--config PATH | --no-config]", 10, 10
               db "Search a directory tree for entries whose name contains", 10
               db "PATTERN, a literal substring (no regex or glob). By default, matching", 10
               db "is case-insensitive unless PATTERN contains an uppercase ASCII letter", 10
               db "(--case smart, the default). --case sensitive and --case insensitive force", 10
               db "one mode; the last --case wins. Case folding affects only PATTERN (ASCII", 10
               db "only); it does not apply to .gitignore rules or --exclude-name matching.", 10
               db "Without a pattern every", 10
               db "entry is listed unless --type restricts the result types.", 10, 10
               db "Options must appear before PATH and PATTERN. --limit, --type, --case,", 10
               db "--separator, --exclude-name, --exclude-type, --color, --quote,", 10
               db "--config, --path and --depth consume the next token greedily as", 10
               db "their value.", 10
               db "-- ends options; any following argument is treated as PATTERN. --help", 10
               db "prints this help and exits 0 anywhere before --, including after", 10
               db "PATTERN or where an option value is expected.", 10, 10
               db "PATH must come before PATTERN. When both are given, the first token is", 10
               db "always the starting directory and the second is the pattern; more than", 10
               db "two positional arguments are an error. The directory must exist, or", 10
               db "zfind reports a starting-path error. A lone positional token containing", 10
               db "'/' and the exact tokens . and .. is an automatic path candidate: a", 10
               db "token that names a directory becomes the starting directory, while a", 10
               db "missing or non-directory one is searched as a pattern. --path DIR", 10
               db "selects the starting directory explicitly and accepts a literal PATTERN", 10
               db "of any spelling. Output paths keep the spelling given for PATH;", 10
               db "redundant trailing slashes are removed. --absolute prefixes that", 10
               db "display root with getcwd(2), keeping the spelling after it; an", 10
               db "absolute PATH already prints absolute paths. The starting directory itself", 10
               db "is never printed, and --type, --no-hidden and --exclude-name apply to", 10
               db "descendants only. An explicitly selected symlink is followed; output", 10
               db "keeps its spelling.", 10, 10
               db "Settings are also read from $XDG_CONFIG_HOME/zfind/config, else", 10
               db "~/.config/zfind/config: one option per line, # starts a comment line.", 10
               db "Command-line options override the file, except --exclude-name, which adds", 10
               db "to it, and --exclude-type, which also adds; a command-line --type replaces", 10
               db "the file's --type values.", 10
               db "--config, --no-config, --show-config, --path, --jsonl and --stats", 10
               db "are command-line only.", 10, 10
               db "Hidden entries are searched like any other, .git and .jj included; --no-hidden", 10
               db "skips entries whose name starts with . and everything inside them.", 10
               db "--hidden states the default explicitly; combining the two is an error.", 10
               db "Without either gitignore flag, rules are off and .git/.jj not pruned.", 10
               db "--no-gitignore states this default explicitly. --gitignore applies", 10
               db "rules and skips both metadata dirs. Without a selected PATH it", 10
               db "requires .git or .jj in cwd; with one it inherits rules from the", 10
               db "nearest repository above that path. Combining the two gitignore", 10
               db "flags is an error. Entries are sorted by", 10
               db "name within each directory; output follows depth-first order.", 10, 10
               db "  --help              show this help and exit", 10
               db "  --separator STR     terminate results with STR, 1-64 bytes", 10
               db "                      (also --separator=STR); decodes \n \t \r \0 \\", 10
               db "                      default: newline", 10
               db "  --case MODE         smart (default), sensitive or insensitive; --case=MODE", 10
               db "                      smart ignores case unless PATTERN contains A-Z", 10
               db "  --gitignore         respect .gitignore rules in .git/.jj repos; skip both", 10
               db "  --no-gitignore      do not apply .gitignore rules (the default)", 10
               db "  --hidden            search hidden entries (the default)", 10
               db "  --no-hidden         skip entries whose name starts with .", 10
               db "  --absolute          prefix results with the current directory, as", 10
               db "                      getcwd(2) reports it; the PATH spelling follows", 10
               db "                      unchanged; an absolute PATH prints absolute paths", 10
               db "  --relative          keep paths relative to PATH (the default);", 10
               db "                      combining the two flags is an error", 10
               db "  --jsonl             one JSON object per result with the path and", 10
               db "                      type; no color or quoting; invalid UTF-8", 10
               db "                      becomes U+FFFD; command-line only; needs a", 10
               db "                      single-newline separator", 10
               db "  --stats             print traversal and filtering counters to stderr", 10
               db "  --exclude-name NAME repeatable; skip entries whose basename is exactly NAME", 10
               db "                      case-sensitive; no glob or '/'", 10
               db "                      also --exclude-name=NAME; matching dirs are pruned", 10
               db "  --limit N|none      print at most N results (0 prints nothing)", 10
               db "                      none: no limit, the default; also --limit=N|none", 10
               db "  --depth RANGE       bound printed and walked depth: ..MAX, MIN..MAX,", 10
               db "                      MIN.., N (= ..N) or all (default: all); also", 10
               db "                      --depth=RANGE; bounds are inclusive; the lower", 10
               db "                      bound filters output, the upper prunes traversal;", 10
               db "                      ..0 prints nothing after validating PATH", 10
               db "  --type TYPE         repeatable; f|file, d|dir|directory,", 10
               db "                      l|symlink or broken; a union of categories;", 10
               db "                      broken links are the symlink subset whose", 10
               db "                      target is definitively gone", 10
               db "                      also --type=TYPE", 10
               db "  --exclude-type TYPE repeatable; f|file, d|dir|directory,", 10
               db "                      l|symlink or broken; subtracts a union;", 10
               db "                      also --exclude-type=TYPE; no pruning", 10
               db "  --color WHEN        color results: auto, always or never (default: auto)", 10
               db "                      also --color=WHEN; auto colors a terminal unless", 10
               db "                      NO_COLOR or TERM=dumb; an unset TERM is plain", 10
               db "                      the config file allows auto and never", 10
               db "  --quote WHEN        shell-quote results: auto, always or never", 10
               db "                      (default: auto); also --quote=WHEN; auto quotes", 10
               db "                      only a terminal, and only that test decides:", 10
               db "                      NO_COLOR and TERM do not; quotes wrap the whole", 10
               db "                      path, the separator stays bare, and a ' becomes", 10
               db "                      '\'' in the ' branch; the config file allows", 10
               db "                      auto and never", 10
               db "  --path DIR          search from DIR instead of the current directory", 10
               db "                      (also --path=DIR); DIR must exist and be a", 10
               db "                      directory; command-line only", 10
               db "  --config PATH       read settings from PATH instead of the default file", 10
               db "                      (also --config=PATH); the file must exist", 10
               db "  --no-config         read no config file", 10
               db "  --show-config       show resolved configuration, defaults commented out", 10
               db "  --                  end options; following arguments are PATTERN", 10
    help_msg_e:
    align 8
    poll_ts     dq 0, 5000000         ; 5 ms: how stale streamed output can get
    align 16
    c_upper_lo: times 16 db 0x40      ; 'A' - 1: pcmpgtb picks x > 0x40
    c_upper_hi: times 16 db 0x5b      ; 'Z' + 1: and 0x5b > x
    c_fold:     times 16 db 0x20
    align 16
    nul_below:                          ; (1 << p) - 1, first NUL at p
%assign j 0
%rep 16
        dd (1 << j) - 1
%assign j j+1
%endrep
    align 16
    lowmask:
%assign i 0
%rep 17
        dd (1 << i) - 1
%assign i i+1
%endrep

; q_class: one byte per input byte, for the --quote bare-set test. Bit 0 set
; means the byte needs no quoting; bit 1 means it also cannot appear inside
; double quotes. Bytes >= 0x80 are bare: no shell metacharacter lives there.
%define QC_BARE     1
%define QC_SINGLE   2
    align 16
    q_class:
%assign qci 0
%rep 256
    %if qci >= 0x80 || (qci >= '0' && qci <= '9') || (qci >= 'A' && qci <= 'Z') || (qci >= 'a' && qci <= 'z')
        db QC_BARE
    %elif qci = '.' || qci = '_' || qci = '+' || qci = '/' || qci = ',' || qci = ':' || qci = '@' || qci = '%' || qci = '-'
        db QC_BARE
    %elif qci = '"' || qci = '$' || qci = '`' || qci = '!' || qci = '\'
        db QC_SINGLE
    %else
        db 0
    %endif
%assign qci qci+1
%endrep

section .bss
    arena_base: resq 1
    g_resv:     resq 1                ; next free arena byte (xadd'd)
    pat_ptr:    resq 1
    pat_len:    resq 1
    pat_buf:    resb PAT_BUF + 16     ; folded, 16-byte-padded pattern copy
    pat_ci:     resq 1                ; 1 = fold case (both filename and pattern bytes)
    excl_n:     resq 1                ; immutable after parsing
    excl_names: resq EXCL_MAX         ; argv or config-buffer pointers, unique and slash-free
    sep_buf:    resb SEP_MAX          ; decoded --separator bytes (may contain NUL)
    sep_len:    resq 1                ; decoded separator length, 1..SEP_MAX
    lim_left:    resq 1               ; writer-only remaining results; -1 = no limit or UINT64_MAX
    limit_given: resq 1               ; read-only after parsing: 1 = a numeric --limit is in force
    limit_mode:  resq 1               ; read-only after startup: 1 = frame results
    lim_total:   resq 1               ; the limit as parsed: the stopped --stats line reports it
    stats_len:   resq 1               ; --stats: bytes built in stats_buf
    stats_totals: resq 12             ; --stats: sums of the TSTATE counters
    stats_buf:   resb 1024            ; --stats: the block being written to fd 2
    depth_min:   resq 1               ; read-only after parsing: shallowest depth to print
    depth_max:   resq 1               ; read-only after parsing: deepest depth to print; -1 = unlimited
    parsed_pat:  resq 1               ; CLI/parser: pattern candidate
    parsed_auto: resq 1               ; CLI/parser: starting-directory candidate
    auto_strict: resq 1               ; parser: candidate is the PATH of two positionals
    pos_seq:     resq 1               ; parser: ordinal of the last positional token
    opts_ended:  resq 1               ; parser: saw "--" before any positional
    path_given:  resq 1               ; parser: --path was supplied
    path_value:  resq 1               ; parser: its value
    sel_path_yes: resq 1              ; a starting directory was selected
    sel_path_ptr: resq 1              ; its spelling (argv memory)
    sel_path_len: resq 1              ; spelling length, trailing '/' removed
    root_fd:     resq 1               ; selected root descriptor, -1 when none
    real_buf:    resb PATH_MAX + 2    ; resolved starting path (root worker only)
    repo_buf:    resb PATH_MAX + 2    ; repository root / ancestor paths
    probe_buf:   resb PATH_MAX + 16   ; marker and /proc/self/fd scratch
    abs_buf:     resb PATH_MAX + 2    ; --absolute display root: cwd + spelling
                                      ;   (its own buffer: root_grp points into it
                                      ;   for the whole run)
    res_ig:     resq 1                ; 0 = default, 1 = --gitignore, 2 = --no-gitignore
    hid_mode:   resb 1                ; 0 = default, 1 = --hidden, 2 = --no-hidden
    abs_mode:   resb 1                ; 0 = default, 1 = --absolute, 2 = --relative
    case_mode:  resb 1                ; --case: 0 = smart (default), 1 = sensitive, 2 = insensitive
    case_seen:  resb 1                ; --case was written by the file or the command line
    limit_seen: resb 1                ; --limit was written, even as an explicit "none"
    sep_seen:   resb 1                ; --separator was written
    color_mode: resb 1                ; 0 = not set, 1 = auto, 2 = always, 3 = never
    cfg_color:  resb 1                ; the config file's color mode, parked while
                                      ;   the command line is parsed (0 = not set)
    color_on:   resb 1                ; resolved once at startup: 1 = emit ANSI
    quote_mode: resb 1                ; --quote: 0 = not set, 1 = auto, 2 = always, 3 = never
    cfg_quote:  resb 1                ; the config file's quote mode, parked like
                                      ;   cfg_color while the command line is parsed
    quote_on:   resb 1                ; resolved once at startup: 1 = quote results
    jsonl_mode: resb 1                ; 1 = --jsonl: one JSON object per result
    flag_stats: resb 1                ; 1 = --stats: print the counters to stderr
    res_type:   resb 32                ; --type bitset: bit index is the canonical
                                       ;   category's d_type value, plus TYPE_B;
                                       ;   so TYPE_D/F/L/B are the masks
    type_seen:  resb 1                 ; a --type set was given
    res_excl:   resb 32                ; --exclude-type bitset, same encoding
    excl_seen:  resb 1                 ; an --exclude-type set was given
    type_filter: resb 1                ; either filter is active
    git_repo:   resq 1
    cfg_mode:   resb 1                ; 0 = default location, 1 = --config, 2 = --no-config
    cfg_hid:    resb 1                ; the config file's modes, parked while the
                                      ;   command line is parsed (0 = not set)
    cfg_abs:    resb 1                ; the config file's --absolute/--relative mode
    flag_show_config: resb 1          ; 1 = --show-config was given
    sc_pass:    resb 1                ; show_config: 0 = commented defaults, 1 = user settings
    cfg_loaded: resb 1                ; 1 = a config file was successfully loaded
    alignb 8
    cfg_ig:     resq 1
    cfg_type:   resq 1                ; the config file's --type bits (first qword of res_type)
    cfg_path:   resq 1                ; file to read (argv string or cfg_pathbuf)
    envp_ptr:   resq 1
    err_path:   resq 1                ; nonzero while the config file is being read:
    err_line:   resq 1                ;   die names this file, and this line if nonzero
    cfg_argv:   resq 3                ; [0] unused, [1] option, [2] its value: one config line
    tstate_map: resq 1
    stacks:     resq 1
    scratch_map: resq 1
    scratch_sz: resq 1                ; per thread
    nthreads:   resq 1                ; walking threads; the main thread writes
    split_min:  resq 1                ; dispatch a level with this many subdirs
    fd_keep:    resq 1                ; per-thread budget of directories kept open
    rl_buf:     resq 2
    work_head:  resq 1                ; LIFO of NEW groups
    pending:    resq 1                ; groups not yet DONE
    group_count: resq 1               ; wide-split groups created
    root_width: resq 1                ; dirs at the first split level
    alignb 64
    root_grp:   resb GRP_SZ           ; static root group
    emit_stack: resb EMIT_STACK_MAX * 24
    alignb 8                          ; futex words must be naturally aligned
    ev_seq:     resq 1                ; dword futex word: work / group state changes
    ev_waiters: resq 1
    bp_seq:     resq 1                ; dword futex word: the writer made progress
    bp_waiters: resq 1
    blk_out:    resq 1                ; blocks handed out and not yet written
    emit_cur:   resq 1                ; record the writer is on (never throttled)
    out_len:    resq 1
    statbuf0:   resb 144              ; pre-thread: .git check, color/quote tty probes
    cfg_pathbuf: resb PATH_MAX        ; default config location
    cfg_buf:    resb CFG_MAX + 2      ; whole config file; excl_names points into it
    err_buf:    resb PATH_MAX + 512   ; "zfind: PATH:LINE: message"
    alignb 4                          ; dword futex word must be aligned
    ign_err_claim: resd 1             ; 0 until a fatal ignore error writes
    cpuset:     resb 128
    out_buf:    resb OUT_SZ
    alignb 64
    ret_heads:  resb 64 * MAX_THREADS ; per owner: blocks the writer returned

section .text
    global _start:function (_start.end_func - _start)

_start:
    mov rbx, [rsp]                   ; argc
    lea rbp, [rsp+8]                 ; argv

    ; Pre-scan argv[1..argc) for --help before the first "--"
    mov r12, 1
.prescan_loop:
    cmp r12, rbx
    jae .prescan_done
    mov rdi, [rbp+r12*8]
    cmp byte [rdi], '-'
    jne .prescan_next
    cmp byte [rdi+1], '-'
    jne .prescan_next
    cmp byte [rdi+2], 0
    je .prescan_done                 ; stop scanning at the first "--"
    lea rsi, [h_long]
    call streq
    je .help
    jmp .prescan_next
.prescan_next:
    inc r12
    jmp .prescan_loop

.prescan_done:
    mov qword [lim_left], -1
    mov qword [limit_given], 0
    mov qword [depth_min], 0
    mov qword [depth_max], -1
    mov qword [root_fd], -1
    mov qword [sep_len], 1
    mov byte [sep_buf], 10
    mov byte [case_seen], 0
    mov byte [limit_seen], 0
    mov byte [sep_seen], 0

    ; Settings come from layers, lowest first: the defaults above, the config
    ; file, then the command line. One parser (parse_args) reads both the file
    ; and argv. Modes (hidden, gitignore) use 0 = "not set by this layer",
    ; so the file's choice is parked while the command line is parsed and
    ; restored for any mode the command line left alone. --type is parked the
    ; same way, as a whole set: a command-line --type drops the file's. Scalars
    ; (--separator, --limit, --case) are plain last-wins overwrites and
    ; --exclude-name accumulates, so neither needs a merge step. All of this
    ; finishes before the first mmap.
    lea rax, [rbp+rbx*8+8]           ; envp follows argv's NULL terminator
    mov [envp_ptr], rax
    call find_config                 ; --config / --no-config (rbx, rbp kept)
    call load_config                 ; the file's settings, if one is selected
    mov al, [hid_mode]
    mov [cfg_hid], al
    mov byte [hid_mode], 0
    mov al, [abs_mode]
    mov [cfg_abs], al
    mov byte [abs_mode], 0
    mov rax, [res_ig]
    mov [cfg_ig], rax
    mov qword [res_ig], 0
    mov rax, [res_type]              ; --type is a filter, so the command line
    mov [cfg_type], rax              ;   replaces the file's set as a whole
    mov qword [res_type], 0          ;   (only d_type values below 64 are ever stored)
    mov byte [type_seen], 0
    mov al, [color_mode]
    mov [cfg_color], al
    mov byte [color_mode], 0
    mov al, [quote_mode]
    mov [cfg_quote], al
    mov byte [quote_mode], 0
    mov rdi, rbp
    mov rsi, rbx
    call parse_args
    mov r13, rax                     ; PATTERN or 0
.merge_hid:
    cmp byte [hid_mode], 0
    jne .merge_abs
    mov al, [cfg_hid]
    mov [hid_mode], al
.merge_abs:
    cmp byte [abs_mode], 0
    jne .merge_ig
    mov al, [cfg_abs]
    mov [abs_mode], al
.merge_ig:
    cmp qword [res_ig], 0
    jne .merge_type
    mov rax, [cfg_ig]
    mov [res_ig], rax
.merge_type:
    cmp byte [type_seen], 0
    jne .merge_excl                 ; command line chose types: the file's are dropped
    mov rax, [cfg_type]
    mov [res_type], rax
    test rax, rax
    setnz byte [type_seen]
.merge_excl:
    mov rax, [res_excl]              ; additive across the file and the command
    test rax, rax                    ;   line, so there is nothing to merge
    setnz byte [excl_seen]
    and rax, [res_type]
    jnz bad_conflict                 ; the same value contradicts itself
    mov al, [type_seen]
    or al, [excl_seen]
    mov [type_filter], al
.merge_color:
    cmp byte [color_mode], 0
    jne .merge_quote
    mov al, [cfg_color]
    mov [color_mode], al
.merge_quote:
    cmp byte [quote_mode], 0
    jne .have_args
    mov al, [cfg_quote]
    mov [quote_mode], al
.have_args:
    cmp byte [flag_show_config], 0
    jne .do_show_config
    cmp byte [jsonl_mode], 0
    je .jsonl_sep_ok
    cmp qword [sep_len], 1
    jne bad_jsonl_sep
    cmp byte [sep_buf], 10
    jne bad_jsonl_sep
.jsonl_sep_ok:
    call select_root                 ; validate/open the starting directory
    call abs_root_setup              ; --absolute: prefix the display root
    cmp qword [depth_max], 0
    je .exit_zero                    ; --depth=..0: nothing below the root prints
    mov r13, [parsed_pat]
    call resolve_color               ; once, before any result
    call resolve_quote               ; once, before any result
    cmp byte [jsonl_mode], 0
    je .modes_ready
    mov byte [color_on], 0           ; JSONL never carries ANSI styling
    mov byte [quote_on], 0           ; the JSON escaping is the quoting
.modes_ready:
    test r13, r13
    jz .no_pat
    mov [pat_ptr], r13
    mov rdi, r13
    call strlen
    mov [pat_len], rax
    jmp .pat_ready
.no_pat:
    mov qword [pat_len], 0
    jmp .pat_ready

.do_show_config:
    call show_config

.help:                                 ; write the usage, then leave: no walk
    mov edi, 1
    lea rsi, [help_msg]
    mov edx, help_msg_e - help_msg
    mov rax, SYS_write
    syscall
    xor edi, edi
    mov rax, SYS_exit_group
    syscall
.exit_zero:                            ; --limit 0 or --depth=..0: nothing to walk
    cmp byte [flag_stats], 0
    je .ez_close
    ; --limit 0 wins over --depth=..0: the depth test reaches this label first
    cmp qword [limit_given], 0
    je .ez_full
    cmp qword [lim_left], 0
    jne .ez_full
    xor eax, eax                     ; emitted: 0
    call stats_stopped
    jmp .ez_close
.ez_full:
    call stats_zero                  ; static all-zero block, no TSTATE to sum
.ez_close:
    mov rdi, [root_fd]
    test rdi, rdi
    js .ez_nofd
    mov rax, SYS_close               ; close the validated starting directory
    syscall
    mov qword [root_fd], -1
.ez_nofd:
    xor edi, edi
    mov eax, SYS_exit_group
    syscall
.pat_ready:                            ; case_mode 0 (smart) falls through to the scan
    cmp byte [case_mode], 1
    je .forced_sensitive
    cmp byte [case_mode], 2
    je .forced_insensitive
    ; smart case: one A-Z anywhere in the pattern makes it case-sensitive
    mov rsi, [pat_ptr]
    mov rcx, [pat_len]
    xor edx, edx
.scan:
    test rcx, rcx
    jz .sc_done
    mov al, [rsi]
    cmp al, 'A'
    jb .sc_next
    cmp al, 'Z'
    jbe .sensitive
.sc_next:
    inc rsi
    dec rcx
    jmp .scan
.sensitive:
    mov edx, 1
.sc_done:
    xor edx, 1
    mov [pat_ci], rdx
    jmp .case_done
.forced_sensitive:
    mov qword [pat_ci], 0
    jmp .case_done
.forced_insensitive:
    mov qword [pat_ci], 1
.case_done:
    ; The matcher reads 16-byte pattern windows, so the pattern needs readable
    ; padding behind it; argv memory has none. Copy it once (folded when pat_ci
    ; is set) into pat_buf. A pattern longer than PAT_BUF keeps the scalar loop
    ; in name_match, which never reads past the pattern byte it compares.
    mov rcx, [pat_len]
    test rcx, rcx
    jz .pat_padded
    cmp rcx, PAT_BUF
    ja .pat_padded
    mov rsi, [pat_ptr]
    lea rdi, [pat_buf]
    cmp qword [pat_ci], 0
    je .pat_copy
.pat_fold:
    mov al, [rsi]
    test al, al
    jz .pat_copied
    cmp al, 'A'
    jb .pat_fold_store
    cmp al, 'Z'
    ja .pat_fold_store
    or al, 0x20
.pat_fold_store:
    mov [rdi], al
    inc rsi
    inc rdi
    jmp .pat_fold
.pat_copy:
    mov al, [rsi]
    test al, al
    jz .pat_copied
    mov [rdi], al
    inc rsi
    inc rdi
    jmp .pat_copy
.pat_copied:
    mov byte [rdi], 0
    lea rax, [pat_buf]
    mov [pat_ptr], rax
.pat_padded:
    ; Decide limit_mode from whether a numeric --limit is in force, not lim_left:
    ; UINT64_MAX stores the same -1 as the no-limit sentinel but is still framed.
    cmp qword [limit_given], 0
    je .no_limit_mode
    cmp qword [lim_left], 0          ; --limit 0 exits before fstat, mmap and threads
    je .exit_zero
    mov qword [limit_mode], 1        ; immutable from here on: print_entry frames results
    mov rax, [lim_left]
    mov [lim_total], rax             ; --stats: a stopped run reports this value
.no_limit_mode:

    ; .gitignore applies only inside a repository, and only when
    ; --gitignore was given (res_ig == 1). State 0 (default) and state 2
    ; (--no-gitignore) both skip repository detection, rule loading and the
    ; metadata prune: git_repo stays 0 and every gate downstream reads 0.
    cmp qword [res_ig], 1
    jne .norepo
    cmp qword [sel_path_yes], 0
    jne .norepo                      ; path-selected: discovered in the root worker
    mov rax, SYS_newfstatat
    mov rdi, AT_FDCWD
    lea rsi, [gitname]
    lea rdx, [statbuf0]
    xor r10d, r10d
    syscall
    test rax, rax
    jns .found_repo
    mov rax, SYS_newfstatat
    mov rdi, AT_FDCWD
    lea rsi, [jjname]
    lea rdx, [statbuf0]
    xor r10d, r10d
    syscall
    test rax, rax
    js .norepo
.found_repo:
    mov qword [git_repo], 1
.norepo:
    xor edi, edi                     ; arena: one big mmap instead of a static
    mov rsi, ARENA_SZ                ; buffer, handed out in chunks, so names
    mov edx, 3                       ; + output cannot overflow it
    mov r10, 0x4022                  ; MAP_PRIVATE|MAP_ANONYMOUS|MAP_NORESERVE
    mov r8, -1
    xor r9d, r9d
    mov eax, SYS_mmap
    syscall
    test rax, rax
    js big
    mov [arena_base], rax
    mov qword [g_resv], 0            ; g_resv counts offsets, not addresses

    call cpu_count
    mov [nthreads], rax
    ; Subdirectories are opened relative to their parent's fd, which saves the
    ; kernel walking the whole path again, so a thread keeps up to FD_KEEP_MAX
    ; directories open while it recurses - fewer if the descriptor limit would
    ; be at risk: (soft limit - 32) / threads. Past the budget, and if the limit
    ; cannot be read, directories are opened by path as before.
    mov edi, 7                       ; RLIMIT_NOFILE
    lea rsi, [rl_buf]
    mov eax, SYS_getrlimit
    syscall
    mov rax, [rl_buf]
    xor ecx, ecx
    cmp rax, 64
    jbe .fdk
    sub rax, 32
    xor edx, edx
    div qword [nthreads]
    mov rcx, rax
    cmp rcx, FD_KEEP_MAX
    jbe .fdk
    mov ecx, FD_KEEP_MAX
.fdk:
%ifdef NO_RELATIVE_OPEN
    xor ecx, ecx
%endif
    mov [fd_keep], rcx
    mov eax, 2                       ; dispatch any level with 2+ subdirs
    mov [split_min], rax

    ; static root group: the whole output tree and the first work item
    lea rax, [root_grp]
    mov qword [rax+GRP_WORK_NEXT], 0
    mov qword [rax+GRP_ITEM_NEXT], 0
    mov dword [rax+GRP_STATE], GRP_NEW
    mov dword [rax+GRP_KIND], GRP_DIR
    mov qword [rax+GRP_FIRST], 0
    mov qword [rax+GRP_LAST], 0
    mov rcx, [sel_path_ptr]
    mov [rax+GRP_PATH], rcx
    mov rcx, [sel_path_len]
    mov [rax+GRP_PATHLEN], rcx
    mov qword [rax+GRP_CHAIN], 0
    mov qword [rax+GRP_DEPTH], 0
    mov qword [rax+GRP_IGNPATH], 0
    mov qword [rax+GRP_IGNLEN], 0
    mov qword [work_head], rax
    mov qword [pending], 1

    ; one state block per thread, zeroed by the kernel
    xor edi, edi
    mov rsi, [nthreads]
    imul rsi, TSTATE_STRIDE
    mov edx, 3
    mov r10, 0x4022
    mov r8, -1
    xor r9d, r9d
    mov eax, SYS_mmap
    syscall
    test rax, rax
    js big
    mov [tstate_map], rax
    ; one stack per thread
    xor edi, edi
    mov rsi, [nthreads]
    imul rsi, STACK_SZ
    mov edx, 3
    mov r10, 0x4022
    mov r8, -1
    xor r9d, r9d
    mov eax, SYS_mmap
    syscall
    test rax, rax
    js big
    mov [stacks], rax
    ; one scratch region per thread. Untouched pages cost nothing, but a strict
    ; overcommit policy counts them, so halve the size until the kernel agrees
    mov rbx, SCRATCH_SZ
.scratch_try:
    xor edi, edi
    mov rsi, [nthreads]
    imul rsi, rbx
    mov edx, 3
    mov r10, 0x4022
    mov r8, -1
    xor r9d, r9d
    mov eax, SYS_mmap
    syscall
    test rax, rax
    jns .scratch_ok
    shr rbx, 1
    cmp rbx, (1 << 22)               ; under 4 MiB per thread: give up
    jae .scratch_try
    jmp big
.scratch_ok:
    mov [scratch_map], rax
    mov [scratch_sz], rbx

    xor r12d, r12d                   ; thread id; the child keeps r12/r13
.spawn_loop:
    cmp r12, [nthreads]
    jae .spawned
    mov r13, r12
    imul r13, TSTATE_STRIDE
    add r13, [tstate_map]            ; its state block
    mov rax, r12
    imul rax, [scratch_sz]
    add rax, [scratch_map]           ; its scratch region
    mov [r13+TSTATE.sc_top], rax
    add rax, [scratch_sz]
    sub rax, 16                      ; tail guard: name_match reads 15 bytes
                                     ; past a name's NUL
    mov [r13+TSTATE.sc_end], rax
    mov rsi, r12
    inc rsi
    imul rsi, STACK_SZ
    add rsi, [stacks]                ; top of its stack
    mov edi, CLONE_FLAGS
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    mov eax, SYS_clone
    syscall
    test rax, rax
    jz thread_main
    inc r12
    jmp .spawn_loop
.spawned:
    call emit_main                   ; the main thread only writes
    cmp byte [flag_stats], 0
    je .stats_done
    call stats_full                  ; a limited run that never stopped lands here too
.stats_done:
    xor edi, edi                     ; every normal path exits 0, even no match
    mov rax, SYS_exit_group
    syscall
_start.end_func:

; parse_args: rdi = argv-like array (entry 0 unused), rsi = entry count ->
; rax = the PATTERN (NUL-terminated) or 0 when there is none. This is the
; option parser for the command line; cfg_line feeds it one config line at a
; time as a one- or two-entry array, so a config option is checked exactly like
; its flag. A config line never reaches the pattern branches, but cfg_line
; still rejects a non-zero result. An option added to this loop is
; automatically valid in the config file: decide that on purpose.
; Errors exit through die. Preserves rbx, rbp, r12, r13.
    global parse_args:function (parse_args.end_func - parse_args)
parse_args:
    push rbx
    push rbp
    push r12
    push r13
    mov rbp, rdi
    mov rbx, rsi
    xor r13d, r13d
    mov qword [parsed_pat], 0
    mov qword [parsed_auto], 0
    mov qword [auto_strict], 0
    mov qword [pos_seq], 0
    mov qword [opts_ended], 0
    mov qword [path_given], 0
    mov qword [path_value], 0
    mov r12, 1
.args_loop:
    cmp r12, rbx
    jae .args_done
    mov rdi, [rbp+r12*8]
    cmp qword [opts_ended], 0
    jne .positional                   ; after "--" everything is positional
    cmp byte [rdi], '-'
    jne .positional
    cmp byte [rdi+1], 0
    je .positional                    ; "-" alone
    cmp qword [pos_seq], 0
    jne .bad_after_positional         ; options must precede positional arguments

    mov rdi, [rbp+r12*8]
    lea rsi, [path_long]
    call streq
    je .opt_path_next
    mov rdi, [rbp+r12*8]
    lea rsi, [path_eq]
    call startswith
    je .opt_path_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [case_long]
    call streq
    je .opt_case
    mov rdi, [rbp+r12*8]
    lea rsi, [case_eq]
    call startswith
    je .opt_case_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [l_long]
    call streq
    je .opt_limit_next
    mov rdi, [rbp+r12*8]
    lea rsi, [t_long]
    call streq
    je .opt_type
    mov rdi, [rbp+r12*8]
    lea rsi, [t_eq]
    call startswith
    je .opt_type_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [color_long]
    call streq
    je .opt_color_next
    mov rdi, [rbp+r12*8]
    lea rsi, [color_eq]
    call startswith
    je .opt_color_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [quote_long]
    call streq
    je .opt_quote_next
    mov rdi, [rbp+r12*8]
    lea rsi, [quote_eq]
    call startswith
    je .opt_quote_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [l_eq]
    call startswith
    je .opt_limit_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [depth_long]
    call streq
    je .opt_depth_next
    mov rdi, [rbp+r12*8]
    lea rsi, [depth_eq]
    call startswith
    je .opt_depth_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [sep_long]
    call streq
    je .opt_sep_next
    mov rdi, [rbp+r12*8]
    lea rsi, [sep_eq]
    call startswith
    je .opt_sep_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [excl_long]
    call streq
    je .opt_excl_next
    mov rdi, [rbp+r12*8]
    lea rsi, [excl_eq]
    call startswith
    je .opt_excl_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [xt_long]
    call streq
    je .opt_xtype
    mov rdi, [rbp+r12*8]
    lea rsi, [xt_eq]
    call startswith
    je .opt_xtype_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [g_long]
    call streq
    je .opt_git
    mov rdi, [rbp+r12*8]
    lea rsi, [nog_long]
    call streq
    je .opt_nogit
    mov rdi, [rbp+r12*8]
    lea rsi, [hidden_long]
    call streq
    je .opt_hidden

    mov rdi, [rbp+r12*8]
    lea rsi, [no_long]
    call streq
    je .opt_nohid
    mov rdi, [rbp+r12*8]
    lea rsi, [abs_long]
    call streq
    je .opt_abs
    mov rdi, [rbp+r12*8]
    lea rsi, [jsonl_long]
    call streq
    je .opt_jsonl
    mov rdi, [rbp+r12*8]
    lea rsi, [stats_long]
    call streq
    je .opt_stats
    mov rdi, [rbp+r12*8]
    lea rsi, [rel_long]
    call streq
    je .opt_rel
    mov rdi, [rbp+r12*8]
    lea rsi, [cfg_long]
    call streq
    je .opt_cfg_next
    mov rdi, [rbp+r12*8]
    lea rsi, [cfg_eq]
    call startswith
    je .opt_cfg_skip
    mov rdi, [rbp+r12*8]
    lea rsi, [nocfg_long]
    call streq
    je .opt_cfg_skip
    mov rdi, [rbp+r12*8]
    lea rsi, [showcfg_long]
    call streq
    je .opt_show_config

    mov rdi, [rbp+r12*8]
    cmp byte [rdi+1], '-'
    jne bad_flag                       ; unknown short flag
    cmp byte [rdi+2], 0
    je .arg_end_opts                   ; "--"
    jmp bad_flag                       ; unknown long flag

.opt_path_next:
    inc r12
    cmp r12, rbx
    jae bad_path_missing
    mov rdi, [rbp+r12*8]
    cmp byte [rdi], '-'
    jne .opt_path_value
    cmp byte [rdi+1], '-'
    jne .opt_path_value               ; "-name" is a value, not an option
    cmp byte [rdi+2], 0
    je bad_path_missing               ; the standalone "--" is not a value
.opt_path_value:                      ; rdi = the value
    cmp byte [rdi], 0
    je bad_path_empty
    cmp qword [path_given], 0
    jne bad_path_repeat
    mov qword [path_given], 1
    mov [path_value], rdi
    inc r12
    jmp .args_loop
.opt_path_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 7                        ; len("--path=")
    cmp byte [rdi], 0
    je bad_path_empty
    cmp qword [path_given], 0
    jne bad_path_repeat
    mov qword [path_given], 1
    mov [path_value], rdi
    inc r12
    jmp .args_loop

.opt_case:
    inc r12
    cmp r12, rbx
    jae bad_case
    mov rdi, [rbp+r12*8]
    jmp .opt_case_value
.opt_case_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 7                         ; len("--case=")
.opt_case_value:                       ; rdi = the value; a scalar, so the last one wins
    lea rsi, [v_smart]
    call streq                         ; streq keeps rdi and rsi
    je .case_smart
    lea rsi, [v_sens]
    call streq
    je .case_sens
    lea rsi, [v_insens]
    call streq
    jne bad_case
    mov byte [case_mode], 2            ; insensitive
    jmp .case_set
.case_sens:
    mov byte [case_mode], 1
    jmp .case_set
.case_smart:
    mov byte [case_mode], 0            ; the default, spelled out
.case_set:
    mov byte [case_seen], 1
    inc r12
    jmp .args_loop

.opt_type:
    inc r12
    cmp r12, rbx
    jae bad_type
    mov rdi, [rbp+r12*8]
    jmp .opt_type_value
.opt_type_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 7                         ; len("--type=")
.opt_type_value:                       ; rdi = the value; aliases share one bit
    call type_bit
    jc bad_type
    bts qword [res_type], rax
.type_set:
    mov byte [type_seen], 1
    inc r12
    jmp .args_loop

.opt_xtype:
    inc r12
    cmp r12, rbx
    jae bad_xtype
    mov rdi, [rbp+r12*8]
    jmp .opt_xtype_value
.opt_xtype_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 15                        ; len("--exclude-type=")
.opt_xtype_value:                      ; rdi = the value; aliases share one bit
    call type_bit
    jc bad_xtype
    bts qword [res_excl], rax
.xtype_set:
    mov byte [excl_seen], 1
    inc r12
    jmp .args_loop

.opt_color_next:
    inc r12
    cmp r12, rbx
    jae bad_color
    mov rdi, [rbp+r12*8]
    jmp .opt_color_value
.opt_color_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 8                         ; len("--color=")
.opt_color_value:                      ; rdi = the value: auto, always or never
    lea rsi, [val_auto]
    call streq
    je .color_auto
    lea rsi, [val_always]
    call streq
    je .color_always
    lea rsi, [val_never]
    call streq
    je .color_never
    jmp bad_color
.color_auto:
    mov al, 1
    jmp .color_set
.color_always:
    ; A config file must not force color: it would silently color every pipe.
    cmp qword [err_path], 0
    jne bad_color_cfg
    mov al, 2
    jmp .color_set
.color_never:
    mov al, 3
.color_set:
    mov [color_mode], al
    inc r12
    jmp .args_loop

.opt_quote_next:
    inc r12
    cmp r12, rbx
    jae bad_quote
    mov rdi, [rbp+r12*8]
    jmp .opt_quote_value
.opt_quote_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 8                         ; len("--quote=")
.opt_quote_value:                      ; rdi = the value: auto, always or never
    lea rsi, [val_auto]
    call streq
    je .quote_auto
    lea rsi, [val_always]
    call streq
    je .quote_always
    lea rsi, [val_never]
    call streq
    je .quote_never
    jmp bad_quote
.quote_auto:
    mov al, 1
    jmp .quote_set
.quote_always:
    ; A config file must not quote every pipe.
    cmp qword [err_path], 0
    jne bad_quote_cfg
    mov al, 2
    jmp .quote_set
.quote_never:
    mov al, 3
.quote_set:
    mov [quote_mode], al
    inc r12
    jmp .args_loop

.opt_git:
    cmp qword [res_ig], 2
    je bad_ig_comb
    mov qword [res_ig], 1
    inc r12
    jmp .args_loop

.opt_nogit:
    cmp qword [res_ig], 1
    je bad_ig_comb
    mov qword [res_ig], 2
    inc r12
    jmp .args_loop

.opt_hidden:
    cmp byte [hid_mode], 2
    je bad_hid_comb
    mov byte [hid_mode], 1
    inc r12
    jmp .args_loop

.opt_nohid:
    cmp byte [hid_mode], 1
    je bad_hid_comb
    mov byte [hid_mode], 2
    inc r12
    jmp .args_loop

.opt_abs:
    cmp byte [abs_mode], 2
    je bad_abs_comb
    mov byte [abs_mode], 1
    inc r12
    jmp .args_loop

.opt_jsonl:
    mov byte [jsonl_mode], 1
    inc r12
    jmp .args_loop

.opt_stats:
    mov byte [flag_stats], 1
    inc r12
    jmp .args_loop

.opt_rel:
    cmp byte [abs_mode], 1
    je bad_abs_comb
    mov byte [abs_mode], 2
    inc r12
    jmp .args_loop

.opt_limit_next:
    inc r12
    cmp r12, rbx
    jae bad_limit
    mov rdi, [rbp+r12*8]
    jmp .opt_limit_value

.opt_limit_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 8                         ; len("--limit=")
.opt_limit_value:                      ; rdi = the value: a whole number or "none"
    lea rsi, [v_none]
    call streq                         ; streq keeps rdi and rsi
    je .limit_none
    call parse_u64
    jc bad_limit                       ; never turns a bad value into "no limit"
    mov [lim_left], rax                ; 0 is a real limit: print nothing
    mov qword [limit_given], 1
    jmp .limit_set
.limit_none:
    mov qword [lim_left], -1           ; no limit; also overwrites a configured one
    mov qword [limit_given], 0
.limit_set:
    mov byte [limit_seen], 1
    inc r12
    jmp .args_loop

.opt_depth_next:
    inc r12
    cmp r12, rbx
    jae bad_depth_missing
    mov rdi, [rbp+r12*8]
    jmp .opt_depth_value

.opt_depth_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 8                         ; len("--depth=")
.opt_depth_value:                      ; rdi = the range
    call parse_depth
    jc bad_depth
    inc r12
    jmp .args_loop

.opt_sep_next:
    inc r12
    cmp r12, rbx
    jae bad_sep_missing
    mov rdi, [rbp+r12*8]
    call parse_sep
    inc r12
    jmp .args_loop

.opt_sep_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 12                        ; len("--separator=")
    call parse_sep
    inc r12
    jmp .args_loop

.opt_excl_next:
    inc r12
    cmp r12, rbx
    jae bad_excl_missing
    mov rdi, [rbp+r12*8]
    jmp .opt_excl_value
.opt_excl_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 15                        ; len("--exclude-name=")
.opt_excl_value:
    cmp byte [rdi], 0
    je bad_excl_empty
    mov r8, rdi
    mov rdx, rdi
.excl_validate:
    cmp byte [rdx], 0
    je .excl_dedupe_start
    cmp byte [rdx], '/'
    je bad_excl_slash
    inc rdx
    jmp .excl_validate
.excl_dedupe_start:
    xor r10d, r10d
.excl_dedupe:
    cmp r10, [excl_n]
    jae .excl_add
    mov rdi, r8
    mov rsi, [excl_names+r10*8]
    call streq
    je .excl_done
    inc r10
    jmp .excl_dedupe
.excl_add:
    cmp qword [excl_n], EXCL_MAX
    jae bad_excl_full
    mov rax, [excl_n]
    mov [excl_names+rax*8], r8
    inc qword [excl_n]
.excl_done:
    inc r12
    jmp .args_loop

.opt_cfg_next:                         ; --config PATH: find_config already took it
    inc r12
    cmp r12, rbx
    jae bad_cfg_missing
.opt_cfg_skip:                         ; --config=PATH, --no-config: nothing to do here
    inc r12
    jmp .args_loop

.opt_show_config:
    mov byte [flag_show_config], 1
    inc r12
    jmp .args_loop

.arg_end_opts:
    mov qword [opts_ended], 1
    inc r12
    jmp .args_loop

.bad_after_positional:
    mov rdi, [rbp+r12*8]
    call die_unexpected

.positional:                          ; rdi = the token, r8 keeps it
    mov r8, rdi
    inc qword [pos_seq]
    cmp qword [opts_ended], 0
    jne .pos_pattern
    cmp qword [path_given], 0
    jne .pos_pattern                  ; --path: positionals are literal patterns
    cmp qword [pos_seq], 1
    je .pos_first
    cmp qword [pos_seq], 2
    je .pos_second
    jmp .bad_two_patterns
.pos_first:
    mov rsi, r8
.scan_slash:
    mov al, [rsi]
    test al, al
    jz .check_dot
    cmp al, '/'
    je .pos_auto
    inc rsi
    jmp .scan_slash
.check_dot:
    cmp byte [r8], '.'
    jne .pos_pattern
    cmp byte [r8+1], 0
    je .pos_auto                      ; "."
    cmp byte [r8+1], '.'
    jne .pos_pattern
    cmp byte [r8+2], 0
    je .pos_auto                      ; ".."
    jmp .pos_pattern
.pos_second:                          ; two positionals: always PATH, then PATTERN
    test r13, r13
    jz .pos_second_auto
    mov [parsed_auto], r13            ; the first token was not path-like
    xor r13d, r13d
.pos_second_auto:
    mov qword [auto_strict], 1        ; validate the first token as the root
    jmp .pos_pattern
.pos_pattern:
    test r13, r13
    jnz .bad_two_patterns
    mov r13, r8
    inc r12
    jmp .args_loop
.pos_auto:
    mov [parsed_auto], r8
    inc r12
    jmp .args_loop
.bad_two_patterns:
    mov rdi, r8
    call die_unexpected

.args_done:
    mov [parsed_pat], r13
    mov rax, r13
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
parse_args.end_func:

; open_dir_follow: rdi = path -> rax = fd, or a negative errno. Opens with
; O_RDONLY|O_DIRECTORY and follows symlinks; no libc.
    global open_dir_follow:function (open_dir_follow.end_func - open_dir_follow)
open_dir_follow:
    mov rsi, rdi
    mov rdi, AT_FDCWD
    mov edx, 0x10000                 ; O_DIRECTORY
    xor r10d, r10d
    mov eax, SYS_openat
    syscall
    ret
open_dir_follow.end_func:

; select_root: turn the parser's candidates into a validated starting
; directory. A lone automatic candidate falls back to a pattern only for
; ENOENT and ENOTDIR; the PATH of two positionals and an explicit --path are
; strict. On success sets sel_path_yes, sel_path_ptr, sel_path_len and root_fd.
    global select_root:function (select_root.end_func - select_root)
select_root:
    push rbx
    push rbp
    push r12
    push r13
    mov qword [sel_path_yes], 0
    mov qword [sel_path_ptr], 0
    mov qword [sel_path_len], 0
    cmp qword [path_given], 0
    jne .explicit
    mov r12, [parsed_auto]
    test r12, r12
    jz .ret
    cmp qword [auto_strict], 0
    jne .strict_path
    mov rdi, r12
    call strlen
    mov r13, rax
    cmp rax, PATH_MAX - 1
    ja .auto_long
    mov rdi, r12
    call open_dir_follow
    test rax, rax
    jns .success
    neg rax
    cmp eax, 2                       ; ENOENT
    je .fallback
    cmp eax, 20                      ; ENOTDIR
    je .fallback
    mov edx, eax
    mov rdi, r12
    mov esi, 3                       ; cannot open starting path (ERRNO)
    call die_start_path
.auto_long:
    mov rdi, r12
    mov esi, 3
    mov edx, 36                      ; ENAMETOOLONG
    call die_start_path
.fallback:                           ; a lone automatic candidate is a pattern
    mov [parsed_pat], r12
    jmp .ret
.explicit:
    mov r12, [path_value]
.strict_path:                        ; r12 = candidate that must be a directory
    test r12, r12
    jz .ret
    mov rdi, r12
    call strlen
    mov r13, rax
    cmp rax, PATH_MAX - 1
    ja .explicit_long
    mov rdi, r12
    call open_dir_follow
    test rax, rax
    jns .success
    neg rax
    mov edx, eax
    mov rdi, r12
    cmp eax, 2
    je .not_exist
    cmp eax, 20
    je .not_dir
    cmp eax, 36
    je .explicit_long
    mov esi, 3
    call die_start_path
.not_exist:
    xor esi, esi
    call die_start_path
.not_dir:
    mov esi, 1
    call die_start_path
.explicit_long:
    mov rdi, r12
    mov esi, 2
    call die_start_path
.success:
    mov [root_fd], rax
    mov [sel_path_ptr], r12
.trim:                               ; remove redundant trailing '/' but keep "/"
    cmp r13, 1
    jbe .trimmed
    cmp byte [r12+r13-1], '/'
    jne .trimmed
    dec r13
    jmp .trim
.trimmed:
    mov [sel_path_len], r13
    mov qword [sel_path_yes], 1
.ret:
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
select_root.end_func:

; abs_root_setup: --absolute repoints the display root at getcwd(2) plus the
; selected spelling, so printed paths are absolute while the walk still uses
; the spelling. The prefix is never resolved: ".." and a symlinked PATH keep
; their spelling, and the cwd is the physical one, as pwd -P reports it. An
; absolute spelling already prints absolute paths, so it is left alone.
    global abs_root_setup:function (abs_root_setup.end_func - abs_root_setup)
abs_root_setup:
    push rbx
    push rbp
    push r12
    push r13
    cmp byte [abs_mode], 1
    jne .ret
    mov r12, [sel_path_ptr]
    mov r13, [sel_path_len]
    test r13, r13
    jz .cwd
    cmp byte [r12], '/'
    je .ret
.cwd:
    lea rdi, [abs_buf]
    mov esi, PATH_MAX
    mov eax, SYS_getcwd
    syscall
    test rax, rax
    js .cwd_fail
    dec rax                          ; the raw syscall counts the trailing NUL
    jz .cwd_empty
    mov rbx, rax                     ; prefix length: "/" alone stays one byte
    cmp r13, 2
    jb .dot
    cmp byte [r12], '.'
    jne .join
    cmp byte [r12+1], '/'
    jne .join
    add r12, 2                       ; "./x" names x
    sub r13, 2
    jmp .join
.dot:
    cmp r13, 1
    jne .join
    cmp byte [r12], '.'
    jne .join
    xor r13d, r13d                   ; "." is the root itself
.join:                               ; rbp = combined length
    lea rbp, [rbx+r13]
    xor edx, edx                     ; separator length
    test r13, r13
    jz .copy
    cmp byte [abs_buf+rbx-1], '/'
    je .copy
    mov edx, 1
    inc rbp
.copy:
    lea rdi, [abs_buf+rbx]
    mov rcx, PATH_MAX + 1
    sub rcx, rbx
    sub rcx, rdx
    mov r8, r13
    cmp r8, rcx
    jbe .room
    mov r8, rcx                      ; too long: the diagnostic names what fits
.room:
    test edx, edx
    jz .spelling
    mov byte [rdi], '/'
    inc rdi
.spelling:
    mov rcx, r8
    mov rsi, r12
    rep movsb
    mov byte [rdi], 0
    cmp rbp, PATH_MAX
    jae .too_long
    lea rax, [abs_buf]
    mov [sel_path_ptr], rax
    mov [sel_path_len], rbp
    jmp .ret
.too_long:
    lea rdi, [abs_buf]
    mov esi, 2                       ; "is too long"
    call die_start_path
.cwd_empty:                          ; impossible: getcwd writes at least '/' and NUL
    mov eax, -5                      ; EIO
.cwd_fail:
    lea rdi, [dot]
    mov esi, 4                       ; "cannot read"
    mov edx, eax
    neg edx                          ; getcwd returns a negative errno
    call die_start_path
.ret:
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
abs_root_setup.end_func:

; find_config: pre-scan argv for --config PATH / --config=PATH / --no-config
; and record the choice in cfg_mode / cfg_path. Like the main loop it stops at
; "--" or the first non-option, and it steps over the value of the options that
; take one, so "--separator --no-config" is a separator, not a config choice.
; Needs rbx = argc, rbp = argv; keeps them.
    global find_config:function (find_config.end_func - find_config)
find_config:
    push r12
    mov r12, 1
.loop:
    cmp r12, rbx
    jae .done
    mov rdi, [rbp+r12*8]
    cmp byte [rdi], '-'
    jne .done                        ; the PATTERN: options are over
    cmp byte [rdi+1], 0
    je .done                         ; "-" alone is a pattern
    cmp byte [rdi+1], '-'
    jne .next                        ; unknown short flag: the main loop rejects it
    cmp byte [rdi+2], 0
    je .done                         ; "--"
    lea rsi, [cfg_long]
    call streq
    je .cfg_next
    mov rdi, [rbp+r12*8]
    lea rsi, [cfg_eq]
    call startswith
    je .cfg_eq
    mov rdi, [rbp+r12*8]
    lea rsi, [nocfg_long]
    call streq
    je .nocfg
    mov rdi, [rbp+r12*8]
    lea rsi, [l_long]
    call streq
    je .skip
    mov rdi, [rbp+r12*8]
    lea rsi, [depth_long]
    call streq
    je .skip
    mov rdi, [rbp+r12*8]
    lea rsi, [t_long]
    call streq
    je .skip
    mov rdi, [rbp+r12*8]
    lea rsi, [xt_long]
    call streq
    je .skip
    mov rdi, [rbp+r12*8]
    lea rsi, [case_long]
    call streq
    je .skip
    mov rdi, [rbp+r12*8]
    lea rsi, [sep_long]
    call streq
    je .skip
    mov rdi, [rbp+r12*8]
    lea rsi, [excl_long]
    call streq
    je .skip
    mov rdi, [rbp+r12*8]
    lea rsi, [color_long]
    call streq
    je .skip
    mov rdi, [rbp+r12*8]
    lea rsi, [quote_long]
    call streq
    je .skip
    mov rdi, [rbp+r12*8]
    lea rsi, [path_long]
    call streq
    je .skip
    jmp .next
.skip:                               ; the next token is this option's value
    inc r12
    jmp .next
.cfg_next:
    inc r12
    cmp r12, rbx
    jae bad_cfg_missing
    mov rdi, [rbp+r12*8]
    jmp .cfg_set
.cfg_eq:
    mov rdi, [rbp+r12*8]
    add rdi, 9                       ; len("--config=")
.cfg_set:
    cmp byte [rdi], 0
    je bad_cfg_missing
    cmp byte [cfg_mode], 2
    je bad_cfg_comb
    mov byte [cfg_mode], 1
    mov [cfg_path], rdi              ; repeated --config: the last one wins
    jmp .next
.nocfg:
    cmp byte [cfg_mode], 1
    je bad_cfg_comb
    mov byte [cfg_mode], 2
.next:
    inc r12
    jmp .loop
.done:
    pop r12
    ret
find_config.end_func:

; cfg_auto_path -> rax = the default config path (in cfg_pathbuf), or 0 if
; neither location can be resolved. $XDG_CONFIG_HOME counts only when it is
; non-empty and absolute; $HOME only when non-empty. Dies if the path would not
; fit in PATH_MAX. The first of duplicate variables wins, as with getenv.
    global cfg_auto_path:function (cfg_auto_path.end_func - cfg_auto_path)
cfg_auto_path:
    mov r8, [envp_ptr]
    xor r9d, r9d                     ; XDG_CONFIG_HOME value
    xor r10d, r10d                   ; HOME value
.env:
    mov rdi, [r8]
    test rdi, rdi
    jz .env_done
    test r9, r9
    jnz .try_home
    lea rsi, [env_xdg]
    call startswith
    jne .try_home
    lea r9, [rdi+16]
    jmp .env_next
.try_home:
    test r10, r10
    jnz .env_next
    lea rsi, [env_home]
    call startswith
    jne .env_next
    lea r10, [rdi+5]
.env_next:
    add r8, 8
    jmp .env
.env_done:
    test r9, r9
    jz .home
    cmp byte [r9], '/'
    jne .home                        ; empty or relative: ignored
    mov r8, r9
    lea r9, [cfg_sfx_xdg]
    mov r10d, cfg_sfx_xdg_e - cfg_sfx_xdg
    jmp .build
.home:
    test r10, r10
    jz .none
    cmp byte [r10], 0
    je .none
    mov r8, r10
    lea r9, [cfg_sfx_home]
    mov r10d, cfg_sfx_home_e - cfg_sfx_home
.build:                              ; r8 = directory, r9 = suffix, r10 = suffix size with its NUL
    mov rdi, r8
    call strlen
    lea rcx, [rax+r10]
    cmp rcx, PATH_MAX
    ja bad_cfg_path
    lea rdi, [cfg_pathbuf]
    mov rsi, r8
    mov rcx, rax
    rep movsb
    mov rsi, r9
    mov rcx, r10
    rep movsb
    lea rax, [cfg_pathbuf]
    ret
.none:
    xor eax, eax
    ret
cfg_auto_path.end_func:

; load_config: read the selected config file and apply it line by line.
; While it runs err_path / err_line are set, so every error is reported as
; "zfind: PATH:LINE: message". A missing default file is normal; a missing
; --config file, an unreadable or oversized file, or any bad line is fatal,
; before the walk. Keeps rbx and rbp.
    global load_config:function (load_config.end_func - load_config)
load_config:
    push r12
    push r13
    push r14
    push r15
    movzx eax, byte [cfg_mode]
    cmp eax, 2
    je .ret                          ; --no-config
    cmp eax, 1
    je .path_ready                   ; --config PATH: cfg_path is set
    call cfg_auto_path
    test rax, rax
    jz .ret                          ; nowhere to look: built-in defaults
    mov [cfg_path], rax
.path_ready:
    mov rax, [cfg_path]
    mov [err_path], rax
    mov qword [err_line], 0
    mov eax, SYS_openat
    mov rdi, AT_FDCWD
    mov rsi, [cfg_path]
    xor edx, edx                     ; O_RDONLY
    xor r10d, r10d
    syscall
    test rax, rax
    jns .opened
    cmp rax, -2                      ; -ENOENT
    je .missing
    cmp rax, -20                     ; -ENOTDIR: a parent is no directory, so the file
    jne bad_cfg_read                 ;   cannot exist (e.g. HOME is a regular file)
.missing:
    cmp byte [cfg_mode], 1
    je bad_cfg_read                  ; a file named with --config must exist
    mov qword [err_path], 0          ; no default config: nothing to load
    jmp .ret
.opened:
    mov byte [cfg_loaded], 1
    mov r12, rax                     ; fd
    xor r13d, r13d                   ; bytes read
.read:
    xor eax, eax                     ; SYS_read: xor is the short encoding
    mov rdi, r12
    lea rsi, [cfg_buf]
    add rsi, r13
    mov edx, CFG_MAX + 1             ; one byte more than allowed: that proves "too large"
    sub rdx, r13
    syscall
    test rax, rax
    js .read_error
    jz .eof
    add r13, rax
    cmp r13, CFG_MAX + 1
    jb .read
    jmp bad_cfg_big
.read_error:
    cmp rax, -4                      ; -EINTR: retry the same read
    je .read
    jmp bad_cfg_read                 ; also a directory (EISDIR)
.eof:
    mov eax, SYS_close
    mov rdi, r12
    syscall
    lea r14, [cfg_buf]
    add r14, r13                     ; end of the content
    mov byte [r14], 0                ; sentinel: the last line needs no newline
    lea r15, [cfg_buf]               ; start of the next line
    xor r12d, r12d                   ; line number
.line:
    cmp r15, r14
    jae .done
    inc r12
    mov [err_line], r12
    mov r13, r15                     ; this line
    mov rsi, r15
.scan:
    cmp rsi, r14
    jae .eol
    mov al, [rsi]
    cmp al, 10
    je .eol
    test al, al
    jz bad_cfg_nul                   ; would silently cut the line short
    inc rsi
    jmp .scan
.eol:
    mov byte [rsi], 0
    lea r15, [rsi+1]
    mov rdi, r13
    call cfg_line
    jmp .line
.done:
    mov qword [err_path], 0
    mov qword [err_line], 0
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    ret
load_config.end_func:

; cfg_line: rdi = one config line, NUL-terminated, newline removed. Blank lines
; and lines whose first non-blank is # do nothing. Anything else must be
; "--name", "--name=value" or "--name value" (surrounding blanks and \r are
; ignored; the value may be wrapped in matching quotes, which are removed).
; It is run through parse_args as a one-entry argv, or a two-entry one when the
; option takes a value (--limit, --type, --case, --separator, --exclude-name,
; --exclude-type, --color, --quote): text after a flag is an error, so a
; line can never carry a second option. The line is edited in place and the
; buffer lives for the whole run: excl_names points into it. --help, --config,
; --no-config, --path and "--" are command-line only, and a positional PATH or
; PATTERN is rejected: a config line never selects a starting directory or
; pattern.
    global cfg_line:function (cfg_line.end_func - cfg_line)
cfg_line:
.lead:                               ; skip leading blanks and \r
    mov al, [rdi]
    cmp al, ' '
    je .lead_next
    cmp al, 9
    je .lead_next
    cmp al, 13
    jne .lead_done
.lead_next:
    inc rdi
    jmp .lead
.lead_done:
    mov rsi, rdi
.tail:                               ; rsi -> the terminating NUL
    cmp byte [rsi], 0
    je .trim
    inc rsi
    jmp .tail
.trim:                               ; drop trailing blanks and \r
    cmp rsi, rdi
    je .trimmed
    mov al, [rsi-1]
    cmp al, ' '
    je .trim_one
    cmp al, 9
    je .trim_one
    cmp al, 13
    jne .trimmed
.trim_one:
    dec rsi
    mov byte [rsi], 0
    jmp .trim
.trimmed:
    mov al, [rdi]
    test al, al
    jz .ret                          ; blank line
    cmp al, '#'
    je .ret                          ; comment
    cmp al, '-'
    jne bad_cfg_notopt
    cmp byte [rdi+1], '-'
    jne bad_cfg_notopt
    mov r10, rdi                     ; the name ends at the first blank or '='
.name:
    mov al, [r10]
    test al, al
    jz .name_end
    cmp al, '='
    je .name_end
    cmp al, ' '
    je .name_end
    cmp al, 9
    je .name_end
    inc r10
    jmp .name
.name_end:
    movzx r8d, byte [r10]            ; what ended the name
    mov byte [r10], 0                ; cut it off to compare it
    lea rsi, [dd_long]
    call streq
    je bad_cfg_cli
    lea rsi, [h_long]
    call streq
    je bad_cfg_cli
    lea rsi, [cfg_long]
    call streq
    je bad_cfg_cli
    lea rsi, [nocfg_long]
    call streq
    je bad_cfg_cli
    lea rsi, [showcfg_long]
    call streq
    je bad_cfg_cli
    lea rsi, [path_long]
    call streq
    je bad_cfg_cli
    lea rsi, [jsonl_long]
    call streq
    je bad_cfg_cli
    lea rsi, [stats_long]
    call streq
    je bad_cfg_cli
    mov [r10], r8b                   ; put it back
    test r8b, r8b
    jz .one                          ; "--name" alone: flag, or a value the parser will miss
    cmp r8b, '='
    je .equals
    mov byte [r10], 0                ; "--name value": the name ends here
    lea rsi, [l_long]
    call streq
    je .split
    lea rsi, [depth_long]
    call streq
    je .split
    lea rsi, [t_long]
    call streq
    je .split
    lea rsi, [xt_long]
    call streq
    je .split
    lea rsi, [case_long]
    call streq
    je .split
    lea rsi, [sep_long]
    call streq
    je .split
    lea rsi, [excl_long]
    call streq
    je .split
    lea rsi, [color_long]
    call streq
    je .split
    lea rsi, [quote_long]
    call streq
    je .split
    ; A flag with text after it. Parse the name alone first, so that an unknown
    ; name is still reported as unknown, then reject the rest of the line.
    mov [cfg_argv+8], rdi
    lea rdi, [cfg_argv]
    mov esi, 2
    call parse_args
    jmp bad_args
.split:                              ; the rest of the line is this option's value
    inc r10
.blanks:
    mov al, [r10]
    cmp al, ' '
    je .blank_next
    cmp al, 9
    jne .value
.blank_next:
    inc r10
    jmp .blanks
.value:                              ; trailing blanks were trimmed, so a value is here
    mov rsi, r10
    call cfg_unquote
    mov [cfg_argv+8], rdi
    mov [cfg_argv+16], r10
    mov esi, 3
    jmp .parse
.equals:                             ; "--name=value" stays one entry
    lea rsi, [r10+1]
    call cfg_unquote
.one:
    mov [cfg_argv+8], rdi
    mov esi, 2
.parse:
    lea rdi, [cfg_argv]
    call parse_args
    test rax, rax
    jnz bad_args                     ; a stray word after a flag
.ret:
    ret
cfg_line.end_func:

; cfg_unquote: rsi = a value, NUL-terminated. If it starts with ' or ", the
; value must end with that same quote and contain no other one; both are
; removed in place. Otherwise it is left alone (so it-s-fine, a"b"). Keeps rdi,
; r8 and r10.
    global cfg_unquote:function (cfg_unquote.end_func - cfg_unquote)
cfg_unquote:
    movzx eax, byte [rsi]
    cmp al, "'"
    je .quoted
    cmp al, '"'
    jne .ret
.quoted:
    lea rdx, [rsi+1]
.find:
    movzx ecx, byte [rdx]
    test cl, cl
    jz bad_cfg_quote                 ; never closed
    cmp cl, al
    je .closing
    inc rdx
    jmp .find
.closing:
    cmp byte [rdx+1], 0
    jne bad_cfg_quote                ; a matching quote inside, or text after it
    mov r11, rsi
    lea r9, [rsi+1]
.shift:
    cmp r9, rdx
    jae .shifted
    mov cl, [r9]
    mov [r11], cl
    inc r9
    inc r11
    jmp .shift
.shifted:
    mov byte [r11], 0
.ret:
    ret
cfg_unquote.end_func:

; strlen: rdi = str -> rax = len.  Scans 32 bytes per AVX2 load rather than one
; byte per iteration.  The first load rounds rdi down to a 32-byte block and the
; leading bytes are masked out of the compare mask, so measuring starts at rdi
; while the load itself stays aligned: an aligned 32-byte load never crosses a
; page, which keeps argv/environ strings (unknown allocation) from faulting
; past their terminator page.  Every later load advances by 32 from an aligned
; address and is equally page-safe.
; Clobbers rax, rcx, rdx, rdi, ymm0, ymm1; keeps rsi, r8-r11, r14, r15.
    global strlen:function (strlen.end_func - strlen)
strlen:
    mov rdx, rdi
    and rdx, -32                     ; first block, rounded down
    mov ecx, edi
    and ecx, 31                      ; bytes of that block before the string
    vpxor ymm1, ymm1, ymm1
    vmovdqa ymm0, [rdx]
    vpcmpeqb ymm0, ymm0, ymm1
    vpmovmskb eax, ymm0
    shr eax, cl                      ; drop the bytes preceding rdi
    test eax, eax
    jz .loop
    bsf eax, eax                     ; first block: already rdi-relative, the length
    vzeroupper                       ; the rest of the code is legacy SSE/scalar
    ret
.loop:
    add rdx, 32
    vmovdqa ymm0, [rdx]
    vpcmpeqb ymm0, ymm0, ymm1
    vpmovmskb eax, ymm0
    test eax, eax
    jz .loop
    bsf eax, eax                     ; NUL offset within this unshifted block
    add rax, rdx                     ; NUL address
    sub rax, rdi                     ; minus the string start
    vzeroupper                       ; the rest of the code is legacy SSE/scalar
    ret
strlen.end_func:

; streq: rdi, rsi = two NUL-terminated strings -> ZF = 1 if they are equal
    global streq:function (streq.end_func - streq)
streq:
    xor ecx, ecx
.loop:
    mov al, [rdi+rcx]
    cmp al, [rsi+rcx]
    jne .ret                         ; ZF = 0 from the cmp
    test al, al
    jz .ret                          ; both ended here: ZF = 1
    inc ecx
    jmp .loop
.ret:
    ret
streq.end_func:

; type_bit: rdi = NUL-terminated --type/--exclude-type value -> eax = the
; canonical category's d_type bit number, CF=1 when the spelling is not one of
; f, file, d, dir, directory, l, symlink or broken. Aliases map to one bit, so
; every later step -- storage, merging, deduplication, conflict checks and
; matching -- sees only the canonical category.
    global type_bit:function (type_bit.end_func - type_bit)
type_bit:
    lea rsi, [tv_f]
    call streq
    je .file
    lea rsi, [tv_file]
    call streq
    je .file
    lea rsi, [tv_d]
    call streq
    je .dir
    lea rsi, [tv_dir]
    call streq
    je .dir
    lea rsi, [tv_dir_long]
    call streq
    je .dir
    lea rsi, [tv_l]
    call streq
    je .link
    lea rsi, [tv_symlink]
    call streq
    je .link
    lea rsi, [tv_broken]
    call streq
    jne .bad
    mov eax, DT_B
    clc
    ret
.link:
    mov eax, DT_LNK
    clc
    ret
.dir:
    mov eax, DT_DIR
    clc
    ret
.file:
    mov eax, DT_REG
    clc
    ret
.bad:
    stc
    ret
type_bit.end_func:

; parse_u64: rdi = NUL-terminated decimal -> rax = value, CF=1 on error
    global parse_u64:function (parse_u64.end_func - parse_u64)
parse_u64:
    xor eax, eax
    xor ecx, ecx                       ; digits seen
.loop:
    movzx edx, byte [rdi]
    test dl, dl
    jz .done
    sub edx, '0'
    cmp edx, 9
    ja .bad
    mov r8, rdx                        ; digit
    mov rsi, 10
    mul rsi                            ; rdx:rax = rax * 10
    test rdx, rdx
    jnz .bad                           ; overflow
    add rax, r8
    jc .bad
    inc ecx
    inc rdi
    jmp .loop
.done:
    test ecx, ecx
    jz .bad                            ; empty value
    clc
    ret
.bad:
    stc
    ret
parse_u64.end_func:

; parse_depth: rdi = NUL-terminated range -> depth_min/depth_max, CF=1 on
; error. Accepts ..MAX (lower 0), MIN..MAX, MIN.. (upper unlimited, stored as
; -1), a bare N (exactly ..N) and the exact token "all". Endpoints are decimal
; through UINT64_MAX; an empty endpoint is the open side, but both empty ("..")
; is an error. The first ".." separates; a second ".." is an error, while a
; stray dot or any other non-digit fails parse_u64. MIN > MAX is an error. The
; lower endpoint is terminated in place for parse_u64 and the byte restored
; immediately; the input is argv or config memory, both writable, and parsing is
; single-threaded.
    global parse_depth:function (parse_depth.end_func - parse_depth)
parse_depth:
    push rbx
    push rbp
    push r12
    push r13
    sub rsp, 16
    mov rbx, rdi
    lea rsi, [v_all]
    call streq
    je .all
    mov rdi, rbx
.find:
    cmp byte [rdi], 0
    je .bare                        ; no ".." at all: a bare N or an empty value
    cmp byte [rdi], '.'
    jne .find_next
    cmp byte [rdi+1], '.'
    je .sep
.find_next:
    inc rdi
    jmp .find
.bare:
    cmp byte [rbx], 0
    je .bad                         ; "" names nothing
    xor ebp, ebp                    ; a bare N is a maximum: ..N
    mov r13, rbx
    jmp .max
.sep:
    mov r12, rdi                    ; the separator
    lea r13, [rdi+2]                ; the upper endpoint
    mov rdi, r13
.find2:
    cmp byte [rdi], 0
    je .one_sep
    cmp byte [rdi], '.'
    jne .find2_next
    cmp byte [rdi+1], '.'
    je .bad                         ; a second ".."
.find2_next:
    inc rdi
    jmp .find2
.one_sep:
    cmp rbx, r12
    jne .have_min
    cmp byte [r13], 0
    je .bad                         ; ".." names no endpoint at all
    xor ebp, ebp
    jmp .max
.have_min:
    mov al, [r12]
    mov [rsp], al
    mov byte [r12], 0
    mov rdi, rbx
    call parse_u64
    mov dl, [rsp]
    mov [r12], dl
    jc .bad
    mov rbp, rax
.max:
    mov [depth_min], rbp
    cmp byte [r13], 0
    je .open
    mov rdi, r13
    call parse_u64
    jc .bad
    cmp rax, rbp
    jb .bad                         ; MIN > MAX
    mov [depth_max], rax
    clc
    jmp .done
.open:
    mov qword [depth_max], -1
    clc
    jmp .done
.all:
    mov qword [depth_min], 0
    mov qword [depth_max], -1
    clc
    jmp .done
.bad:
    stc
.done:
    lea rsp, [rsp+16]                ; lea, not add: keep the CF result
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
parse_depth.end_func:

; parse_sep: rdi = NUL-terminated argv value -> sep_buf/sep_len. Decodes exactly
; \n, \t, \r, \0 and \\; every other byte is literal. The result is a byte
; string, not a C string, and may contain NUL. Errors exit through die.
; Only caller-saved registers are touched; r12 stays the argv index.
    global parse_sep:function (parse_sep.end_func - parse_sep)
parse_sep:
    lea rsi, [sep_buf]
    xor ecx, ecx                       ; decoded bytes
.loop:
    movzx eax, byte [rdi]
    test al, al
    jz .done
    inc rdi
    cmp al, 92                         ; '\\'
    jne .store
    movzx eax, byte [rdi]
    test al, al
    jz bad_sep_incomplete
    inc rdi
    cmp al, 'n'
    je .esc_n
    cmp al, 't'
    je .esc_t
    cmp al, 'r'
    je .esc_r
    cmp al, '0'
    je .esc_0
    cmp al, 92
    jne bad_sep_escape
    jmp .store
.esc_n:
    mov al, 10
    jmp .store
.esc_t:
    mov al, 9
    jmp .store
.esc_r:
    mov al, 13
    jmp .store
.esc_0:
    xor eax, eax
.store:
    cmp rcx, SEP_MAX
    jae bad_sep_long
    mov [rsi+rcx], al
    inc rcx
    jmp .loop
.done:
    test rcx, rcx
    jz bad_sep_empty
    mov [sep_len], rcx
    mov byte [sep_seen], 1
    ret
parse_sep.end_func:

; strcmp: rdi = str1, rsi = str2 -> flags / eax difference
    global strcmp:function (strcmp.end_func - strcmp)
strcmp:
.loop:
    movzx eax, byte [rdi]
    movzx edx, byte [rsi]
    cmp al, dl
    jne .diff
    test al, al
    jz .diff
    inc rdi
    inc rsi
    jmp .loop
.diff:
    sub eax, edx
    ret
strcmp.end_func:

; show_byte: al = byte to append to out_buf
    global show_byte:function (show_byte.end_func - show_byte)
show_byte:
    push rbx
    sub rsp, 8
    mov rbx, [out_len]
    cmp rbx, OUT_SZ - 8
    jb .no_flush
    push rax
    sub rsp, 8
    call out_flush
    add rsp, 8
    pop rax
    xor ebx, ebx
.no_flush:
    mov [out_buf + rbx], al
    inc qword [out_len]
    add rsp, 8
    pop rbx
    ret
show_byte.end_func:

; show_str: rsi = pointer, rdx = length
    global show_str:function (show_str.end_func - show_str)
show_str:
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov r12, rsi
    mov r13, rdx
.loop:
    test r13, r13
    jz .done
    mov rbx, [out_len]
    cmp rbx, OUT_SZ - 8
    jb .fits
    call out_flush
    xor ebx, ebx
.fits:
    mov rax, OUT_SZ - 8
    sub rax, rbx
    cmp r13, rax
    jbe .copy_all
    mov rcx, rax
    jmp .do_copy
.copy_all:
    mov rcx, r13
.do_copy:
    lea rdi, [out_buf + rbx]
    mov rsi, r12
    push rcx
    rep movsb
    pop rcx
    add [out_len], rcx
    add r12, rcx
    sub r13, rcx
    jmp .loop
.done:
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    ret
show_str.end_func:

; show_cstr: rsi = NUL-terminated string
    global show_cstr:function (show_cstr.end_func - show_cstr)
show_cstr:
    push rsi
    mov rdi, rsi
    call strlen
    mov rdx, rax
    pop rsi
    jmp show_str
show_cstr.end_func:

; show_u64: rax = number to format in decimal
    global show_u64:function (show_u64.end_func - show_u64)
show_u64:
    push rbx
    push r12
    xor ebx, ebx
    mov r12, 10
.dig:
    xor edx, edx
    div r12
    add dl, '0'
    push rdx
    inc ebx
    test rax, rax
    jnz .dig
.pop:
    pop rax
    call show_byte
    dec ebx
    jnz .pop
    pop r12
    pop rbx
    ret
show_u64.end_func:

; show_type_opt: rdi = prefix (e.g. sc_type_pfx), rsi = type name (e.g. tv_file)
    global show_type_opt:function (show_type_opt.end_func - show_type_opt)
show_type_opt:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rsi, rbx
    call show_cstr
    mov rsi, r12
    call show_cstr
    mov al, 10
    call show_byte
    pop r12
    pop rbx
    ret
show_type_opt.end_func:

; show_config: format resolved configuration and exit 0
; shortcut: a value holding both ' and " cannot be written in the config file's
;   quote syntax at all, so it is emitted single-quoted and does not re-read;
;   upgrade if the config format ever gains escapes for the enclosing quote
    global show_config:function (show_config.end_func - show_config)
show_config:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8

    ; 1. Configuration source header, then the legend and its blank line
    cmp byte [cfg_mode], 2
    je .hdr_nocfg
    cmp byte [cfg_loaded], 1
    je .hdr_file
    lea rsi, [sc_hdr_pfx]
    call show_cstr
    lea rsi, [sc_hdr_none]
    call show_cstr
    jmp .hdr_legend
.hdr_nocfg:
    lea rsi, [sc_hdr_pfx]
    call show_cstr
    lea rsi, [sc_hdr_nocfg]
    call show_cstr
    jmp .hdr_legend
.hdr_file:
    lea rsi, [sc_hdr_pfx]
    call show_cstr
    mov rsi, [cfg_path]
    call show_cstr
    mov al, 10
    call show_byte
.hdr_legend:
    lea rsi, [sc_hdr_legend]
    call show_cstr

    ; 2. Every option the user left at its built-in default, commented out
    mov byte [sc_pass], 0
    call sc_emit_options

    ; 3. Every option the user set, uncommented, after one blank line
    call sc_has_user_lines
    test eax, eax
    jz .flush_and_exit
    mov al, 10
    call show_byte
    mov byte [sc_pass], 1
    call sc_emit_options

.flush_and_exit:
    call out_flush
    xor edi, edi
    mov eax, SYS_exit_group
    syscall
show_config.end_func:

; sc_emit_options: one pass over the option list, in the fixed order the dump
;   documents. sc_pass = 0 emits each option the user left at its default,
;   behind "# "; sc_pass = 1 emits each option the user set. --type,
;   --exclude-name and --exclude-type have no default, so pass 1 is their only
;   pass. Every option therefore appears exactly once, and the output stays
;   valid config syntax: a commented line is inert.
    global sc_emit_options:function (sc_emit_options.end_func - sc_emit_options)
sc_emit_options:

.show_jsonl:
    ; Command-line only, so the user pass only; no default line exists
    cmp byte [sc_pass], 0
    je .show_case
    cmp byte [jsonl_mode], 0
    je .show_stats
    lea rsi, [sc_jsonl_note]
    call show_cstr
.show_stats:
    ; Likewise command-line only, and likewise no default line
    cmp byte [flag_stats], 0
    je .show_case
    lea rsi, [sc_stats_note]
    call show_cstr

.show_case:
    ; Scalar: --case
    lea rdi, [case_seen]
    call sc_want
    je .show_color
    call sc_pfx
    cmp byte [case_mode], 1
    je .case_1
    cmp byte [case_mode], 2
    je .case_2
    lea rsi, [sc_case_smart]
    call show_cstr
    jmp .show_color
.case_1:
    lea rsi, [sc_case_sens]
    call show_cstr
    jmp .show_color
.case_2:
    lea rsi, [sc_case_insens]
    call show_cstr

.show_color:
    ; Scalar: --color
    lea rdi, [color_mode]
    call sc_want
    je .show_limit
    cmp byte [color_mode], 2
    je .col_2
    cmp byte [color_mode], 3
    je .col_3
    call sc_pfx
    lea rsi, [sc_col_auto]
    call show_cstr
    jmp .show_limit
.col_2:
    ; the config file rejects "always": a comment plus a note stays inert
    lea rsi, [sc_col_always_note]
    call show_cstr
    jmp .show_limit
.col_3:
    call sc_pfx
    lea rsi, [sc_col_never]
    call show_cstr

.show_limit:
    ; Scalar: --limit
    lea rdi, [limit_seen]
    call sc_want
    je .show_quote
    call sc_pfx
    cmp qword [limit_given], 0
    jne .lim_num
    lea rsi, [sc_lim_none]
    call show_cstr
    jmp .show_quote
.lim_num:
    lea rsi, [sc_lim_pfx]
    call show_cstr
    mov rax, [lim_left]
    call show_u64
    mov al, 10
    call show_byte

.show_quote:
    ; Scalar: --quote
    lea rdi, [quote_mode]
    call sc_want
    je .show_sep
    cmp byte [quote_mode], 2
    je .q_always
    cmp byte [quote_mode], 3
    je .q_never
    call sc_pfx
    lea rsi, [sc_quote_auto]
    call show_cstr
    jmp .show_sep
.q_always:
    ; the config file rejects "always": a comment plus a note stays inert
    lea rsi, [sc_quote_always_note]
    call show_cstr
    jmp .show_sep
.q_never:
    call sc_pfx
    lea rsi, [sc_quote_never]
    call show_cstr

.show_sep:
    ; Scalar: --separator
    lea rdi, [sep_seen]
    call sc_want
    je .show_modes
    call sc_pfx
    lea rsi, [sc_sep_pfx]
    call show_cstr
    mov r12, [sep_len]
    xor ebx, ebx
    xor r14d, r14d
    xor r13, r13
.sep_check:
    cmp r13, r12
    jae .sep_check_done
    movzx eax, byte [sep_buf + r13]
    cmp al, 0
    je .sep_needs_quote
    cmp al, 9
    je .sep_needs_quote
    cmp al, 10
    je .sep_needs_quote
    cmp al, 13
    je .sep_needs_quote
    cmp al, 92
    je .sep_needs_quote
    cmp al, 32
    je .sep_needs_quote
    cmp al, 34
    je .sep_has_dq
    cmp al, "'"
    je .sep_has_sq
    inc r13
    jmp .sep_check
.sep_has_dq:
    mov r15d, 1                      ; a " in the value rules out a " wrapper
    jmp .sep_needs_quote
.sep_has_sq:
    mov r14d, 1
.sep_needs_quote:
    mov ebx, 1
    inc r13
    jmp .sep_check
.sep_check_done:
    test ebx, ebx
    jz .sep_no_quote
    test r14d, r14d
    jz .sep_wrap_sq
    test r15d, r15d                  ; holds both quotes: no wrapper can hold it
    jnz .sep_wrap_sq
    mov r15b, '"'
    jmp .sep_quote_char_ready
.sep_wrap_sq:
    mov r15b, "'"
.sep_quote_char_ready:
    mov al, r15b
    call show_byte
    xor r13, r13
.sep_emit_quoted:
    cmp r13, r12
    jae .sep_emit_quoted_done
    movzx eax, byte [sep_buf + r13]
    cmp al, 0
    je .esc_0
    cmp al, 9
    je .esc_t
    cmp al, 10
    je .esc_n
    cmp al, 13
    je .esc_r
    cmp al, 92
    je .esc_slash
    call show_byte
    inc r13
    jmp .sep_emit_quoted
.esc_0:
    mov al, 92
    call show_byte
    mov al, '0'
    call show_byte
    inc r13
    jmp .sep_emit_quoted
.esc_t:
    mov al, 92
    call show_byte
    mov al, 't'
    call show_byte
    inc r13
    jmp .sep_emit_quoted
.esc_n:
    mov al, 92
    call show_byte
    mov al, 'n'
    call show_byte
    inc r13
    jmp .sep_emit_quoted
.esc_r:
    mov al, 92
    call show_byte
    mov al, 'r'
    call show_byte
    inc r13
    jmp .sep_emit_quoted
.esc_slash:
    mov al, 92
    call show_byte
    mov al, 92
    call show_byte
    inc r13
    jmp .sep_emit_quoted
.sep_emit_quoted_done:
    mov al, r15b
    call show_byte
    mov al, 10
    call show_byte
    jmp .show_modes
.sep_no_quote:
    lea rsi, [sep_buf]
    mov rdx, r12
    call show_str
    mov al, 10
    call show_byte

.show_modes:
    ; Mode: --hidden / --no-hidden
    lea rdi, [hid_mode]
    call sc_want
    je .show_git
    call sc_pfx
    cmp byte [hid_mode], 2
    je .hid_no
    lea rsi, [sc_hid]
    call show_cstr
    jmp .show_git
.hid_no:
    lea rsi, [sc_nohid]
    call show_cstr

.show_git:
    ; Mode: --gitignore / --no-gitignore
    lea rdi, [res_ig]
    call sc_want
    je .show_abs
    call sc_pfx
    cmp qword [res_ig], 1
    je .git_yes
    lea rsi, [sc_nogit]
    call show_cstr
    jmp .show_abs
.git_yes:
    lea rsi, [sc_git]
    call show_cstr

.show_abs:
    ; Mode: --relative / --absolute
    lea rdi, [abs_mode]
    call sc_want
    je .emit_types
    call sc_pfx
    cmp byte [abs_mode], 1
    je .abs_yes
    lea rsi, [sc_rel]
    call show_cstr
    jmp .emit_types
.abs_yes:
    lea rsi, [sc_abs]
    call show_cstr

.emit_types:
    ; Result type filters: no default, so the user pass only
    cmp byte [sc_pass], 0
    je .emit_xnames
    cmp byte [type_seen], 0
    jz .emit_xnames
    test qword [res_type], TYPE_F
    jz .t_d
    lea rdi, [sc_type_pfx]
    lea rsi, [tv_file]
    call show_type_opt
.t_d:
    test qword [res_type], TYPE_D
    jz .t_l
    lea rdi, [sc_type_pfx]
    lea rsi, [tv_dir_long]
    call show_type_opt
.t_l:
    test qword [res_type], TYPE_L
    jz .t_b
    lea rdi, [sc_type_pfx]
    lea rsi, [tv_symlink]
    call show_type_opt
.t_b:
    test qword [res_type], TYPE_B
    jz .emit_xnames
    lea rdi, [sc_type_pfx]
    lea rsi, [tv_broken]
    call show_type_opt

.emit_xnames:
    ; Basename exclusions (sorted order): no default, so the user pass only
    cmp byte [sc_pass], 0
    je .emit_xtypes
    mov r12, [excl_n]
    test r12, r12
    jz .emit_xtypes
    cmp r12, 1
    jbe .xnames_sorted
    xor r13, r13
.sort_outer:
    mov r14, r13
    inc r14
.sort_inner:
    cmp r14, r12
    jae .sort_outer_next
    mov rdi, [excl_names + r13*8]
    mov rsi, [excl_names + r14*8]
    call strcmp
    jle .sort_no_swap
    mov rax, [excl_names + r13*8]
    mov rbx, [excl_names + r14*8]
    mov [excl_names + r13*8], rbx
    mov [excl_names + r14*8], rax
.sort_no_swap:
    inc r14
    jmp .sort_inner
.sort_outer_next:
    inc r13
    cmp r13, r12
    jb .sort_outer
.xnames_sorted:
    xor r13, r13
.xnames_loop:
    cmp r13, r12
    jae .emit_xtypes
    mov rsi, [excl_names + r13*8]
    mov rdi, rsi
    xor ebx, ebx
    xor r15d, r15d
    mov al, [rdi]
    cmp al, '"'
    je .xname_lead_quote
    cmp al, "'"
    jne .xname_scan_ws
.xname_lead_quote:
    mov ebx, 1                       ; a value must not open with a bare quote
.xname_scan_ws:
    mov al, [rdi]
    test al, al
    jz .xname_scan_ws_done
    cmp al, ' '
    je .xname_has_ws
    cmp al, 9
    je .xname_has_ws
    cmp al, '"'
    je .xname_has_dq
    inc rdi
    jmp .xname_scan_ws
.xname_has_dq:
    mov r15d, 1                      ; a " in the value rules out a " wrapper
    inc rdi
    jmp .xname_scan_ws
.xname_has_ws:
    mov ebx, 1
    inc rdi
    jmp .xname_scan_ws
.xname_scan_ws_done:
    test ebx, ebx
    jz .xname_no_ws
    mov r14b, '"'
    test r15d, r15d                  ; holds both quotes: no wrapper can hold it
    jz .xname_wrap_ready
    mov r14b, "'"
.xname_wrap_ready:
    push rsi
    lea rsi, [sc_xname_pfx]
    call show_cstr
    mov al, r14b
    call show_byte
    pop rsi
    call show_cstr
    mov al, r14b
    call show_byte
    mov al, 10
    call show_byte
    jmp .xname_next
.xname_no_ws:
    push rsi
    lea rsi, [sc_xname_pfx]
    call show_cstr
    pop rsi
    call show_cstr
    mov al, 10
    call show_byte
.xname_next:
    inc r13
    jmp .xnames_loop

.emit_xtypes:
    ; Type exclusions: no default, so the user pass only
    cmp byte [sc_pass], 0
    je .done
    cmp byte [excl_seen], 0
    jz .done
    test qword [res_excl], TYPE_F
    jz .xt_d
    lea rdi, [sc_xtype_pfx]
    lea rsi, [tv_file]
    call show_type_opt
.xt_d:
    test qword [res_excl], TYPE_D
    jz .xt_l
    lea rdi, [sc_xtype_pfx]
    lea rsi, [tv_dir_long]
    call show_type_opt
.xt_l:
    test qword [res_excl], TYPE_L
    jz .xt_b
    lea rdi, [sc_xtype_pfx]
    lea rsi, [tv_symlink]
    call show_type_opt
.xt_b:
    test qword [res_excl], TYPE_B
    jz .done
    lea rdi, [sc_xtype_pfx]
    lea rsi, [tv_broken]
    call show_type_opt

.done:
    ret
sc_emit_options.end_func:

; sc_want: rdi = address of an option's "set by the user" byte -> ZF=1 when the
;   current pass emits that option: pass 0 wants it unset, pass 1 wants it set
    global sc_want:function (sc_want.end_func - sc_want)
sc_want:
    mov al, [rdi]
    test al, al
    setnz al
    cmp byte [sc_pass], 0
    je .defaults
    test al, al
    ret
.defaults:
    xor al, 1
    test al, al
    ret
sc_want.end_func:

; sc_pfx: emit the "# " that comments out a built-in default line
    global sc_pfx:function (sc_pfx.end_func - sc_pfx)
sc_pfx:
    cmp byte [sc_pass], 0
    jne .done
    lea rsi, [sc_def_pfx]
    call show_cstr
.done:
    ret
sc_pfx.end_func:

; sc_has_user_lines -> eax = 1 when at least one option is set by the user
    global sc_has_user_lines:function (sc_has_user_lines.end_func - sc_has_user_lines)
sc_has_user_lines:
    cmp byte [case_seen], 0
    jne .yes
    cmp byte [color_mode], 0
    jne .yes
    cmp byte [limit_seen], 0
    jne .yes
    cmp byte [quote_mode], 0
    jne .yes
    cmp byte [sep_seen], 0
    jne .yes
    cmp byte [hid_mode], 0
    jne .yes
    cmp qword [res_ig], 0
    jne .yes
    cmp byte [abs_mode], 0
    jne .yes
    cmp byte [jsonl_mode], 0
    jne .yes
    cmp byte [flag_stats], 0
    jne .yes
    cmp byte [type_seen], 0
    jne .yes
    cmp qword [excl_n], 0
    jne .yes
    cmp byte [excl_seen], 0
    jne .yes
    xor eax, eax
    ret
.yes:
    mov eax, 1
    ret
sc_has_user_lines.end_func:

; startswith: rdi = string, rsi = prefix -> ZF=1 if string begins with prefix
    global startswith:function (startswith.end_func - startswith)
startswith:
    xor ecx, ecx
.loop:
    mov al, [rsi+rcx]
    test al, al
    jz .yes
    cmp al, [rdi+rcx]
    jne .no
    inc ecx
    jmp .loop
.yes:
    xor eax, eax                       ; ZF=1
    ret
.no:
    or eax, 1                          ; ZF=0
    ret
startswith.end_func:

; env_find: rdi = "NAME=" (NUL-terminated) -> rax = the value after '=', or 0.
; The first variable with that exact name wins, as with getenv.
    global env_find:function (env_find.end_func - env_find)
env_find:
    push rbx
    push r12
    push r13
    mov rbx, rdi                     ; the prefix
    call strlen
    mov r12, rax                     ; prefix length
    mov r13, [envp_ptr]
.loop:
    mov rdi, [r13]
    test rdi, rdi
    jz .none
    mov rsi, rbx
    call startswith
    je .found
    add r13, 8
    jmp .loop
.found:
    mov rax, [r13]
    add rax, r12
    jmp .ret
.none:
    xor eax, eax
.ret:
    pop r13
    pop r12
    pop rbx
    ret
env_find.end_func:

; resolve_color: turn color_mode (0/1 auto, 2 always, 3 never) into color_on.
; The environment and the terminal check apply only to auto. NO_COLOR counts
; only when set to a non-empty string (no-color.org); an unset TERM means plain
; (ripgrep/anstyle-query) and TERM=dumb means plain. Runs once, before the walk.
    global resolve_color:function (resolve_color.end_func - resolve_color)
resolve_color:
    push rbx
    movzx eax, byte [color_mode]
    cmp eax, 2
    je .on                           ; always
    cmp eax, 3
    je .off                          ; never
    ; auto (or unset: the built-in default)
    lea rdi, [env_no_color]
    call env_find
    test rax, rax
    jz .term
    cmp byte [rax], 0
    jne .off                         ; NO_COLOR=<non-empty>
.term:
    lea rdi, [env_term]
    call env_find
    test rax, rax
    jz .off                          ; TERM unset
    cmp byte [rax], 'd'
    jne .tty
    cmp byte [rax+1], 'u'
    jne .tty
    cmp byte [rax+2], 'm'
    jne .tty
    cmp byte [rax+3], 'b'
    jne .tty
    cmp byte [rax+4], 0
    je .off                          ; TERM=dumb
.tty:
    mov eax, SYS_ioctl
    mov edi, 1                       ; stdout
    mov esi, 0x5401                  ; TCGETS
    lea rdx, [statbuf0]
    syscall
    test rax, rax
    js .off                          ; not a terminal
.on:
    mov byte [color_on], 1
    jmp .ret
.off:
    mov byte [color_on], 0
.ret:
    pop rbx
    ret
resolve_color.end_func:

; resolve_quote: turn quote_mode (0/1 auto, 2 always, 3 never) into quote_on.
; Only the isatty test decides: NO_COLOR and TERM are about color, not quoting,
; because quoting is not decoration. Runs once, before the walk.
    global resolve_quote:function (resolve_quote.end_func - resolve_quote)
resolve_quote:
    movzx eax, byte [quote_mode]
    cmp eax, 2
    je .on                           ; always
    cmp eax, 3
    je .off                          ; never
    ; auto (or unset: the built-in default)
    mov eax, SYS_ioctl
    mov edi, 1                       ; stdout
    mov esi, 0x5401                  ; TCGETS
    lea rdx, [statbuf0]
    syscall
    test rax, rax
    js .off                          ; not a terminal
.on:
    mov byte [quote_on], 1
    ret
.off:
    mov byte [quote_on], 0
    ret
resolve_quote.end_func:

; cpu_count -> rax = walking thread count, 2..MAX_THREADS (the main thread
; writes and is not counted). -DFORCE_THREADS=n pins it for stress tests.
    global cpu_count:function (cpu_count.end_func - cpu_count)
cpu_count:
%ifdef FORCE_THREADS
    mov eax, FORCE_THREADS
    ret
%endif
    mov eax, SYS_sched_getaffinity
    xor edi, edi                     ; pid 0 = this thread
    mov esi, 128                     ; cpusetsize
    lea rdx, [cpuset]                ; mask
    syscall
    test rax, rax
    js .fallback
    xor ecx, ecx
    mov rsi, 128
.bits:
    test rsi, rsi
    jz .got
    dec rsi
    bt [cpuset], rsi
    adc ecx, 0
    jmp .bits
.got:
    test ecx, ecx
    jz .fallback
    cmp ecx, MAX_THREADS
    jbe .ok
    mov ecx, MAX_THREADS
.ok:
    cmp ecx, 2
    jae .ok2
    mov ecx, 2
.ok2:
    mov rax, rcx
    ret
.fallback:
    mov eax, 4
    ret
cpu_count.end_func:

; thread_main: entered by a fresh clone with r12 = its id, r13 = its state block
; and its own stack.  Every thread claims groups from the shared work stack
; until pending is zero; whoever claims the root group performs its prepass and
; publishes the first level for the others.
    global thread_main:function (thread_main.end_func - thread_main)
thread_main:
    mov r14, r13
    mov [r14+TSTATE.id], r12
    mov qword [r14+TSTATE.parent_fd], -1
    call run_workers
    mov eax, SYS_exit                ; leave the other threads alone
    xor edi, edi
    syscall
thread_main.end_func:

; run_workers: claim NEW groups from the LIFO until pending is zero and none
; are left.  The snapshot-before-check protocol prevents lost wake-ups.
    global run_workers:function (run_workers.end_func - run_workers)
run_workers:
.loop:
    mov edx, [ev_seq]
    cmp qword [pending], 0
    jne .try
    cmp qword [work_head], 0
    je .done
.try:
    call pop_group
    test rax, rax
    jz .sleep
    mov rdi, rax
    xor esi, esi                     ; path_ready = 0
    call walk_group
    jmp .loop
.sleep:
    xor r10d, r10d
    call ev_sleep
    jmp .loop
.done:
    ret
run_workers.end_func:

; pop_group -> rax = a NEW group, now RUNNING, or 0.  Stale stack entries for
; groups that another worker already claimed, or that finished, are skipped.
    global pop_group:function (pop_group.end_func - pop_group)
pop_group:
.retry:
    mov rax, [work_head]
    test rax, rax
    jz .none
    mov rcx, [rax+GRP_WORK_NEXT]
    lock cmpxchg [work_head], rcx
    jne .retry
    mov rdx, rax
    xor eax, eax                     ; expected state NEW
    mov ecx, GRP_RUNNING
    lock cmpxchg dword [rdx+GRP_STATE], ecx
    jne .retry
    mov rax, rdx
    ret
.none:
    xor eax, eax
    ret
pop_group.end_func:

; notify_ev: something the writer or an idle worker may be waiting for changed.
; The increment is the full barrier that orders the caller's stores before the
; waiter check; a waiter that registers later sees the new value in the futex.
    global notify_ev:function (notify_ev.end_func - notify_ev)
notify_ev:
    lock inc dword [ev_seq]
    cmp dword [ev_waiters], 0
    je .ret
    lea rdi, [ev_seq]
    mov esi, FUTEX_WAKE_PRIV
    mov edx, WAKE_ALL
    mov eax, SYS_futex
    syscall
.ret:
    ret
notify_ev.end_func:

; ev_sleep: edx = the ev_seq value read BEFORE the caller's last look at the
; state, r10 = relative timeout or 0. A change in between makes the futex
; return at once, so no wake-up can be lost.
    global ev_sleep:function (ev_sleep.end_func - ev_sleep)
ev_sleep:
    lock inc dword [ev_waiters]
    lea rdi, [ev_seq]
    mov esi, FUTEX_WAIT_PRIV
    mov eax, SYS_futex
    syscall
    lock dec dword [ev_waiters]
    ret
ev_sleep.end_func:

; is_meta_name: rdi = component, rsi = length -> eax = 1 for ".git" or ".jj"
    global is_meta_name:function (is_meta_name.end_func - is_meta_name)
is_meta_name:
    cmp rsi, 4
    jne .maybe_jj
    cmp dword [rdi], '.git'
    jne .no
    mov eax, 1
    ret
.maybe_jj:
    cmp rsi, 3
    jne .no
    cmp word [rdi], '.j'
    jne .no
    cmp byte [rdi+2], 'j'
    jne .no
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret
is_meta_name.end_func:

; root_ign_setup: called by the root worker when a starting path was selected.
; Resolves the already-open root descriptor through /proc/self/fd, finds the
; nearest repository marker by walking ancestors, builds the repository-relative
; ignore match path, loads inherited .gitignore files parent-to-child, and
; checks whether an inherited rule hides the root. Returns eax = 1 when the
; root must not be traversed. No path selected leaves everything as it was.
    global root_ign_setup:function (root_ign_setup.end_func - root_ign_setup)
root_ign_setup:
    push rbx
    push rbp
    push r12
    push r13
    push r15
    sub rsp, 64
    ; [rsp+0]=resolved length [rsp+8]=probe length [rsp+16]=repo length
    ; [rsp+24]=relative length [rsp+32]=relative pointer [rsp+40]=next step
    ; [rsp+48]=next relative start [rsp+56]=scratch
    xor eax, eax
    cmp qword [sel_path_yes], 0
    je .ret
    cmp qword [res_ig], 1
    jne .ret
    ; /proc/self/fd/<root_fd>
    lea rdi, [probe_buf]
    lea rsi, [proc_fd]
    mov ecx, 14
    rep movsb
    mov rax, [root_fd]
    xor ecx, ecx
    mov r10d, 10
.digits:
    xor edx, edx
    div r10
    add dl, '0'
    push rdx
    inc ecx
    test rax, rax
    jnz .digits
.pop:
    pop rdx
    mov [rdi], dl
    inc rdi
    dec ecx
    jnz .pop
    mov byte [rdi], 0
    mov eax, SYS_readlink
    lea rdi, [probe_buf]
    lea rsi, [real_buf]
    mov edx, PATH_MAX
    syscall
    test rax, rax
    js bad_path_resolve
    cmp rax, PATH_MAX
    jae bad_path_resolve
    mov [rsp+0], rax
.trim:
    cmp rax, 1
    jbe .trimmed
    cmp byte [real_buf+rax-1], '/'
    jne .trimmed
    dec rax
    jmp .trim
.trimmed:
    mov [rsp+0], rax
    mov r8, rax                      ; probe starts at the selected root
.probe:
    mov [rsp+8], r8
    lea rdi, [probe_buf]
    lea rsi, [real_buf]
    mov rdx, r8
    lea rcx, [gitname]
    call join_path
    mov rax, SYS_newfstatat
    mov rdi, AT_FDCWD
    lea rsi, [probe_buf]
    lea rdx, [r14+statbuf]
    xor r10d, r10d
    syscall
    test rax, rax
    js .try_jj
    mov eax, [r14+statbuf+24]
    and eax, 0xF000
    cmp eax, 0x4000                  ; .git directory
    je .found_repo
    cmp eax, 0x8000                  ; .git file
    je .found_repo
.try_jj:
    mov r8, [rsp+8]
    lea rdi, [probe_buf]
    lea rsi, [real_buf]
    mov rdx, r8
    lea rcx, [jjname]
    call join_path
    mov rax, SYS_newfstatat
    mov rdi, AT_FDCWD
    lea rsi, [probe_buf]
    lea rdx, [r14+statbuf]
    xor r10d, r10d
    syscall
    test rax, rax
    js .up
    mov eax, [r14+statbuf+24]
    and eax, 0xF000
    cmp eax, 0x4000                  ; .jj must be a directory
    je .found_repo
.up:
    mov r8, [rsp+8]
    cmp r8, 1
    jbe .no_repo
.uploop:
    dec r8
    cmp byte [real_buf+r8], '/'
    jne .uploop
    test r8, r8
    jz .at_root
    jmp .probe
.at_root:
    mov r8, 1
    jmp .probe
.found_repo:
    mov rax, [rsp+8]
    mov [rsp+16], rax
    mov qword [git_repo], 1
    ; repository-relative match path
    mov rcx, [rsp+0]
    sub rcx, rax
    jz .rel_empty
    mov rdx, [rsp+16]
    cmp byte [real_buf+rdx], '/'
    jne bad_path_resolve
    lea rdx, [real_buf+rdx+1]
    dec rcx
    mov [rsp+24], rcx
    mov [rsp+32], rdx
    jmp .rel_ready
.rel_empty:
    mov qword [rsp+24], 0
    mov qword [rsp+32], 0
.rel_ready:
    ; metadata pruning: a root equal to or below .git/.jj
    mov rax, [rsp+24]
    test rax, rax
    jnz .scan_rel
    mov rcx, [rsp+0]
    mov r9, rcx
.bloop:
    test r9, r9
    jz .bzero
    dec r9
    cmp byte [real_buf+r9], '/'
    jne .bloop
    lea rdi, [real_buf+r9+1]
    mov rsi, [rsp+0]
    sub rsi, r9
    dec rsi
    call is_meta_name
    test eax, eax
    jnz .skip
    jmp .meta_done
.bzero:
    lea rdi, [real_buf]
    mov rsi, [rsp+0]
    call is_meta_name
    test eax, eax
    jnz .skip
    jmp .meta_done
.scan_rel:
    xor r8d, r8d
.scan_comp:
    mov r11, [rsp+32]
    mov rcx, r8
.scan_slash:
    cmp rcx, [rsp+24]
    jae .scan_last
    cmp byte [r11+rcx], '/'
    je .scan_end
    inc rcx
    jmp .scan_slash
.scan_end:
    lea rdi, [r11+r8]
    mov rsi, rcx
    sub rsi, r8
    call is_meta_name
    test eax, eax
    jnz .skip
    inc rcx
    mov r8, rcx
    jmp .scan_comp
.scan_last:
    lea rdi, [r11+r8]
    mov rsi, [rsp+24]
    sub rsi, r8
    call is_meta_name
    test eax, eax
    jnz .skip
.meta_done:
    ; publish the ignore match path for this root and its descendants
    mov rcx, [rsp+24]
    mov [r14+ign_len], rcx
    test rcx, rcx
    jz .ign_ready
    mov rsi, [rsp+32]
    lea rdi, [r14+ign_buf]
    rep movsb
    mov byte [rdi], 0
.ign_ready:
    ; ancestors: the repository root, then each directory down to the
    ; selected root's parent, all in parent-to-child order
    lea rsi, [real_buf]
    lea rdi, [repo_buf]
    mov rcx, [rsp+16]
    rep movsb
    mov byte [rdi], 0
    mov rbx, [rsp+16]                ; repository path length
    cmp qword [rsp+24], 0
    je .root_check
    lea rdi, [repo_buf]
    mov rsi, rbx
    xor edx, edx                     ; repository root prefix is empty
    call load_ignore
    xor r8d, r8d
.anc_loop:
    mov r11, [rsp+32]
    mov rcx, r8
.anc_find:
    cmp rcx, [rsp+24]
    jae .root_check                  ; no slash: this is the selected root
    cmp byte [r11+rcx], '/'
    je .anc_comp
    inc rcx
    jmp .anc_find
.anc_comp:
    mov r9, rcx
    sub r9, r8                       ; component length
    lea rdi, [repo_buf+rbx]
    mov byte [rdi], '/'
    inc rdi
    inc rbx
    lea rsi, [r11+r8]
    mov rcx, r9
    rep movsb
    add rbx, r9
    lea rax, [r8+r9]
    inc rax
    mov [rsp+48], rax                ; next component start
    mov rdx, rax                     ; prefix ends after this component + '/'
    lea rdi, [repo_buf]
    mov rsi, rbx
    call load_ignore
    mov r8, [rsp+48]
    jmp .anc_loop
.root_check:
    cmp qword [rsp+24], 0
    je .not_ignored
    cmp qword [r14+ig_chain], 0
    je .not_ignored                  ; no inherited rules: nothing can ignore it
    xor r8d, r8d                     ; component start in the relative path
.prefix_loop:
    mov rcx, r8
.prefix_find:
    cmp rcx, [rsp+24]
    jae .prefix_last
    cmp byte [r14+ign_buf+rcx], '/'
    je .prefix_boundary
    inc rcx
    jmp .prefix_find
.prefix_boundary:
    mov byte [r14+ign_buf+rcx], 0    ; check this ancestor on its own
    lea rdi, [r14+ign_buf+r8]
    lea rsi, [r14+ign_buf]
    mov edx, 1
    push rcx
    call ig_ignored_bounded          ; rcx = this component's path length
    pop rcx
    mov byte [r14+ign_buf+rcx], '/'
    test al, al
    jnz .skip
    lea r8, [rcx+1]
    jmp .prefix_loop
.prefix_last:
    lea rdi, [r14+ign_buf+r8]
    lea rsi, [r14+ign_buf]
    mov edx, 1
    mov rcx, [rsp+24]
    call ig_ignored_bounded
    test al, al
    jnz .skip
.not_ignored:
    xor eax, eax
    jmp .ret
.no_repo:
    xor eax, eax                     ; --gitignore stays inactive for this root
    jmp .ret
.skip:
    mov eax, 1
.ret:
    add rsp, 64
    pop r15
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
root_ign_setup.end_func:

; walk_group: rdi = GRP.  Saves the caller's walk context, executes the group's
; directory or range body, marks it DONE, then helps any child groups that are
; still NEW.  f_deep is deliberately preserved: an inline child runs while the
; caller's directory descriptors are still open.
    global walk_group:function (walk_group.end_func - walk_group)
walk_group:
    push rbx
    push rbp
    push r12
    push r13
    sub rsp, 112
    mov rax, [r14+TSTATE.no_split]
    mov [rsp+0], rax
    mov rax, [r14+path_len]
    mov [rsp+8], rax
    mov rax, [r14+f_deep]
    mov [rsp+16], rax
    mov rax, [r14+ig_nrules]
    mov [rsp+24], rax
    mov rax, [r14+ig_chain]
    mov [rsp+32], rax
    mov rax, [r14+cur_task]
    mov [rsp+40], rax
    mov rax, [r14+cur_blk]
    mov [rsp+48], rax
    mov rax, [r14+cur_grp]
    mov [rsp+56], rax
    mov rax, [r14+TSTATE.parent_fd]
    mov [rsp+64], rax
    mov rax, [r14+TSTATE.child_name]
    mov [rsp+72], rax
    mov rax, [r14+TSTATE.tab_ptr]
    mov [rsp+80], rax
    mov rax, [r14+TSTATE.tab_n]
    mov [rsp+88], rax
    mov rax, [r14+ign_len]
    mov [rsp+96], rax
    mov rax, [r14+ign_entry]
    mov [rsp+104], rax
    mov rbx, rdi
    mov [r14+cur_grp], rbx
    mov qword [r14+cur_task], 0
    mov qword [r14+cur_blk], 0
    mov rax, [rbx+GRP_DEPTH]
    mov [r14+f_deep], rax
    mov rdx, [rbx+GRP_PATHLEN]
    mov rsi, [rbx+GRP_PATH]
    lea rdi, [r14+path_buf]
    test rdx, rdx
    jz .term
    mov rcx, rdx
    rep movsb
.term:
    mov byte [rdi], 0
    mov [r14+path_len], rdx
    mov rax, [rbx+GRP_CHAIN]
    mov [r14+ig_chain], rax
    mov qword [r14+ig_nrules], 0
    mov rcx, [rbx+GRP_IGNLEN]
    mov [r14+ign_len], rcx
    mov rsi, [rbx+GRP_IGNPATH]
    test rcx, rcx
    jz .ign_ready
    lea rdi, [r14+ign_buf]
    rep movsb
.ign_ready:
    mov qword [r14+TSTATE.parent_fd], -1
    lea rax, [root_grp]
    cmp rbx, rax
    jne .not_root_group
    call root_ign_setup
    test eax, eax
    jnz .root_skip
    jmp .dispatch
.not_root_group:
    cmp qword [root_width], NESTED_WIDTH_MAX
    jbe .dispatch
    mov qword [r14+TSTATE.no_split], 1
.dispatch:
    cmp dword [rbx+GRP_KIND], GRP_RANGE
    je .range
    call walk_dir
    jmp .body_done
.range:
    call walk_range
    jmp .body_done
.root_skip:                          ; inherited rules hide the selected root
    mov rdi, [root_fd]
    test rdi, rdi
    js .body_done
    mov rax, SYS_close
    syscall
    mov qword [root_fd], -1
.body_done:
    mov rdi, [r14+cur_task]
    test rdi, rdi
    jz .no_record
    mov qword [r14+cur_task], 0
    mov qword [r14+cur_blk], 0
    call mark_done
.no_record:
    mov dword [rbx+GRP_STATE], GRP_DONE
    lock dec qword [pending]
    call notify_ev
    mov rdi, rbx
    call help_group
    mov rax, [rsp+0]
    mov [r14+TSTATE.no_split], rax
    mov rax, [rsp+8]
    mov [r14+path_len], rax
    mov rax, [rsp+16]
    mov [r14+f_deep], rax
    mov rax, [rsp+24]
    mov [r14+ig_nrules], rax
    mov rax, [rsp+32]
    mov [r14+ig_chain], rax
    mov rax, [rsp+40]
    mov [r14+cur_task], rax
    mov rax, [rsp+48]
    mov [r14+cur_blk], rax
    mov rax, [rsp+56]
    mov [r14+cur_grp], rax
    mov rax, [rsp+64]
    mov [r14+TSTATE.parent_fd], rax
    mov rax, [rsp+72]
    mov [r14+TSTATE.child_name], rax
    mov rax, [rsp+80]
    mov [r14+TSTATE.tab_ptr], rax
    mov rax, [rsp+88]
    mov [r14+TSTATE.tab_n], rax
    mov rax, [rsp+96]
    mov [r14+ign_len], rax
    mov rax, [rsp+104]
    mov [r14+ign_entry], rax
    add rsp, 112
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
walk_group.end_func:

; push_group: rdi = a fully initialised NEW group.  Publish it on the global
; LIFO and account for it before the notify.
    global push_group:function (push_group.end_func - push_group)
push_group:
    lock inc qword [pending]
.retry:
    mov rax, [work_head]
    mov [rdi+GRP_WORK_NEXT], rax
    lock cmpxchg [work_head], rdi
    jne .retry
    jmp notify_ev
push_group.end_func:

; make_group: rdi = display path length. Copies path_buf[0..len), the current
; ignore match path (ign_buf[0..ign_entry)) and the current ignore chain into
; a fully initialised NEW directory group and pushes it. The group is not
; linked yet; the wide prepass builds all siblings before publishing.
    global make_group:function (make_group.end_func - make_group)
make_group:
    lock inc qword [group_count]
    push rbx
    push rbp
    push r12
    push r13
    push r15
    mov r12, rdi
    mov r15, [r14+ign_entry]
    mov rdi, GRP_SZ
    call alloc
    mov rbx, rax
    lea rdi, [r12+1]
    call alloc
    mov r13, rax
    lea rsi, [r14+path_buf]
    mov rdi, r13
    mov rcx, r12
    rep movsb
    mov byte [rdi], 0
    lea rdi, [r15+1]
    call alloc
    mov rbp, rax
    lea rsi, [r14+ign_buf]
    mov rdi, rbp
    mov rcx, r15
    rep movsb
    mov byte [rdi], 0
    mov qword [rbx+GRP_WORK_NEXT], 0
    mov qword [rbx+GRP_ITEM_NEXT], 0
    mov dword [rbx+GRP_STATE], GRP_NEW
    mov dword [rbx+GRP_KIND], GRP_DIR
    mov qword [rbx+GRP_FIRST], 0
    mov qword [rbx+GRP_LAST], 0
    mov [rbx+GRP_PATH], r13
    mov [rbx+GRP_PATHLEN], r12
    mov [rbx+GRP_IGNPATH], rbp
    mov [rbx+GRP_IGNLEN], r15
    mov rax, [r14+ig_chain]
    mov [rbx+GRP_CHAIN], rax
    mov rax, [r14+f_deep]
    mov [rbx+GRP_DEPTH], rax
    mov qword [rbx+GRP_TAB], 0
    mov qword [rbx+GRP_NAMES], 0
    mov qword [rbx+GRP_N], 0
    mov rdi, rbx
    call push_group
    mov rax, rbx
    pop r15
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
make_group.end_func:

; link_group: rdi = a NEW (or already claimed/done) child group.  Close the
; current text record so the group lands at this exact output position, link
; it, then claim it if it is still NEW.  Claiming means executing it inline;
; the wide prepass has already pushed every sibling, so this cannot serialise
; the level.  If another worker claimed it, that worker owns it.
    global link_group:function (link_group.end_func - link_group)
link_group:
    push rbx
    push r15
    mov r15, rdi
    mov rdi, [r14+cur_task]
    test rdi, rdi
    jz .no_record
    mov qword [r14+cur_task], 0
    mov qword [r14+cur_blk], 0
    call mark_done
.no_record:
    mov rdi, [r14+cur_grp]
    mov rsi, r15
    mov edx, GRP_TAG
    call append_item
    xor eax, eax
    mov ecx, GRP_RUNNING
    lock cmpxchg dword [r15+GRP_STATE], ecx
    jne .done
    mov rdi, r15
    call walk_group
.done:
    pop r15
    pop rbx
    ret
link_group.end_func:

; help_group: rdi = a completed group.  Make one pass over its immutable item
; list and execute any child group still NEW.  Children claimed by another
; worker are simply skipped; text records are not work.
    global help_group:function (help_group.end_func - help_group)
help_group:
    push rbx
    push rbp
    push r12
    push r13
    mov r12, rdi
    mov r13, [r12+GRP_FIRST]
.loop:
    test r13, r13
    jz .done
    mov rax, r13
    test al, 1
    jz .record
    and rax, -2
    mov rbx, rax
    mov r13, [rbx+GRP_ITEM_NEXT]     ; immutable: advance before executing
    xor eax, eax                     ; expected NEW
    mov ecx, GRP_RUNNING
    lock cmpxchg dword [rbx+GRP_STATE], ecx
    jne .loop
    mov rdi, rbx
    call walk_group
    jmp .loop
.record:
    and rax, -2
    mov r13, [rax+REC_NEXT]
    jmp .loop
.done:
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
help_group.end_func:

; mark_done: rdi = record. Its blocks and HEAD are final; tell the writer.
    global mark_done:function (mark_done.end_func - mark_done)
mark_done:
    mov dword [rdi+REC_DONE], 1
    jmp notify_ev
mark_done.end_func:

; emit_main: the main thread.  It walks the output tree in order, writing each
; record as its producer fills it, and flushes whenever it has to wait.
    global emit_main:function (emit_main.end_func - emit_main)
emit_main:
    lea rdi, [root_grp]
    jmp emit_group
emit_main.end_func:

; emit_group: rdi = root group.  One explicit stack frame per open group:
;   +0 group, +8 current tagged item, +16 ready byte (24-byte stride).
; The current item is kept until its NEXT is known to be zero and the group is
; observed DONE; STATE is always read before FIRST/NEXT.  See
; IMPL_TASK_SPLIT.md section 7.
    global emit_group:function (emit_group.end_func - emit_group)
emit_group:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov qword [emit_stack+0], rbx
    mov rax, [rbx+GRP_FIRST]
    mov qword [emit_stack+8], rax
    mov byte [emit_stack+16], 0
    xor r12d, r12d                   ; top frame index
.loop:
    lea rbx, [emit_stack]
    mov rax, r12
    imul rax, 24
    add rbx, rax                     ; rbx = frame
    mov rax, [rbx+8]
    test rax, rax
    jz .wait_first
    cmp byte [rbx+16], 0
    jne .advance
    jmp .dispatch
.wait_first:
    mov r13d, [ev_seq]               ; before the checks, see ev_sleep
    mov rcx, [rbx]
    mov edx, [rcx+GRP_STATE]         ; STATE before FIRST
    mov rax, [rcx+GRP_FIRST]
    test rax, rax
    jnz .set_item
    cmp edx, GRP_DONE
    je .pop
    call out_flush
    mov edx, r13d
    xor r10d, r10d
    call ev_sleep
    jmp .loop
.set_item:
    mov [rbx+8], rax
    mov byte [rbx+16], 0
    jmp .dispatch
.advance:
    mov r13d, [ev_seq]
    mov rcx, [rbx]
    mov edx, [rcx+GRP_STATE]         ; STATE before NEXT
    mov rax, [rbx+8]
    test al, 1
    jz .rec_next
    and rax, -2
    mov rax, [rax+GRP_ITEM_NEXT]
    jmp .next_ready
.rec_next:
    and rax, -2
    mov rax, [rax+REC_NEXT]
.next_ready:
    test rax, rax
    jnz .set_next
    cmp edx, GRP_DONE
    je .pop
    call out_flush
    mov edx, r13d
    xor r10d, r10d
    call ev_sleep
    jmp .loop
.set_next:
    mov [rbx+8], rax
    mov byte [rbx+16], 0
    jmp .dispatch
.dispatch:
    mov rax, [rbx+8]
    test al, 1
    jnz .push_child
    mov rbx, rax
    mov [emit_cur], rbx              ; this record's producer is not throttled
    lock inc dword [bp_seq]
    cmp dword [bp_waiters], 0
    je .emit
    lea rdi, [bp_seq]
    mov esi, FUTEX_WAKE_PRIV
    mov edx, WAKE_ALL
    mov eax, SYS_futex
    syscall
.emit:
    call emit_record
    lea rcx, [emit_stack]
    mov rax, r12
    imul rax, 24
    add rcx, rax
    mov byte [rcx+16], 1             ; record finished
    jmp .loop
.push_child:
    and rax, -2
    lea rcx, [r12+1]
    cmp rcx, EMIT_STACK_MAX
    jae .overflow
    mov rdi, rax                     ; child group
    lea rax, [r12+1]
    imul rax, 24
    lea rdx, [emit_stack]
    add rdx, rax                     ; child frame
    mov [rdx+0], rdi
    mov rax, [rdi+GRP_FIRST]
    mov [rdx+8], rax
    mov byte [rdx+16], 0
    inc r12
    jmp .loop
.pop:
    test r12, r12
    jz .finish
    dec r12
    lea rcx, [emit_stack]
    mov rax, r12
    imul rax, 24
    add rcx, rax
    mov byte [rcx+16], 1             ; parent's child item finished
    jmp .loop
.overflow:
    jmp big
.finish:
    call out_flush
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
emit_group.end_func:

; emit_record: rbx = record. Writes its blocks as they fill, hands each block
; back to its owner once written, returns when the record is done and drained.
; Clobbers rbp (current block), r13 (bytes of it written), r14 (done snapshot),
; r15 (ev_seq snapshot).
    global emit_record:function (emit_record.end_func - emit_record)
emit_record:
    xor ebp, ebp
    xor r13d, r13d
.iter:
    mov r15d, [ev_seq]               ; before the checks, see ev_sleep
    mov r14d, [rbx+REC_DONE]         ; before the data: a 1 means they are final
    test rbp, rbp
    jnz .blk
    mov rbp, [rbx+REC_HEAD]
    test rbp, rbp
    jz .idle
    xor r13d, r13d
.blk:
    mov rcx, [rbp+BLK_USED]
    cmp rcx, r13
    jbe .drained
    lea rdi, [rbp+BLK_HDR]
    add rdi, r13
    mov rsi, rcx
    sub rsi, r13
    mov r13, rcx
    call out_put
    jmp .iter
.drained:
    mov rax, [rbp+BLK_NEXT]
    test rax, rax
    jz .idle
    mov rcx, [rbp+BLK_USED]          ; USED is final once NEXT is set: look again
    cmp rcx, r13
    ja .blk
    mov rdi, rbp
    mov rbp, rax                     ; read before recycle reuses BLK_NEXT
    xor r13d, r13d
    call recycle
    jmp .iter
.idle:
    test r14d, r14d
    jnz .complete
    call out_flush                   ; nothing more right now: let the lines out
    mov edx, r15d
    lea r10, [poll_ts]               ; lines do not notify, so look again soon
    call ev_sleep
    jmp .iter
.complete:
    test rbp, rbp
    jz .ret
    mov rdi, rbp
    call recycle
.ret:
    ret
emit_record.end_func:

; recycle: rdi = a block the writer is done with. Back to its owner's list (only
; the owner takes from it, and takes everything at once, so no ABA), and wake
; one producer that was waiting for room.
    global recycle:function (recycle.end_func - recycle)
recycle:
    mov rax, [rdi+BLK_OWNER]
    shl rax, 6
    lea rcx, [ret_heads]
    add rcx, rax
    mov rax, [rcx]
.push:
    mov [rdi+BLK_NEXT], rax
    lock cmpxchg [rcx], rdi
    jne .push
    lock dec qword [blk_out]
    lock inc dword [bp_seq]
    cmp dword [bp_waiters], 0
    je .ret
    lea rdi, [bp_seq]
    mov esi, FUTEX_WAKE_PRIV
    mov edx, 1
    mov eax, SYS_futex
    syscall
.ret:
    ret
recycle.end_func:

; out_put: rdi = bytes, rsi = length. One buffered write() per OUT_SZ, so a
; 1.5M-line search is a few hundred syscalls instead of one per line.
; Without a limit, copy the bytes unchanged. With --limit, the bytes are frames
; from print_entry: a u16 payload length followed by the payload. Copy no
; headers, decrement lim_left once per frame and, after the Nth payload, flush
; and exit_group. Every chunk starts and ends on a frame boundary (print_entry
; publishes BLK_USED only after a whole frame), so no parser state crosses
; calls. A payload fits in OUT_SZ, so a flush never splits one.
; shortcut: frames never span blocks, so a chunk always holds whole frames.
; out_put pushes rbx/r12/r13, so emit_record's callee-saved registers survive.
    global out_put:function (out_put.end_func - out_put)
out_put:                                ; rdi = bytes, rsi = length
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    cmp qword [limit_mode], 0
    jne .frames
.loop:                                  ; no limit: the copy loop, unchanged
    test r12, r12
    jz .done
    mov rcx, [out_len]
    mov rax, OUT_SZ
    sub rax, rcx                        ; room left
    cmp r12, rax
    jbe .fits
    mov rdx, rax
    jmp .copy
.fits:
    mov rdx, r12
.copy:
    lea rdi, [out_buf]
    add rdi, rcx
    mov rsi, rbx
    mov rcx, rdx                        ; bytes for this run
    rep movsb
    add [out_len], rdx
    sub r12, rdx
    add rbx, rdx
    cmp qword [out_len], OUT_SZ
    jne .loop
    call out_flush
    jmp .loop

.frames:
    test r12, r12
    jz .done
    movzx r13d, word [rbx]              ; payload length; chunk is frame-aligned
    add rbx, 2
    sub r12, 2
    mov rcx, [out_len]
    mov rax, OUT_SZ
    sub rax, rcx
    cmp r13, rax
    jbe .frame_fits
    call out_flush
    xor ecx, ecx
.frame_fits:
    lea rdi, [out_buf]
    add rdi, rcx
    mov rsi, rbx
    mov rcx, r13
    rep movsb
    add [out_len], r13
    add rbx, r13
    sub r12, r13
    dec qword [lim_left]
    jnz .frames
    call out_flush
    cmp byte [flag_stats], 0
    je .limit_exit
    mov rax, [lim_total]             ; the traversal counters would be a race
    call stats_stopped
.limit_exit:
    xor edi, edi
    mov eax, SYS_exit_group          ; exit_group: workers die with us
    syscall

.done:
    pop r13
    pop r12
    pop rbx
    ret
out_put.end_func:

    global out_flush:function (out_flush.end_func - out_flush)
out_flush:
    push rbx                         ; syscall clobbers rcx and r11
    xor ebx, ebx                     ; bytes successfully written
.loop:
    cmp rbx, [out_len]
    jae .done
    mov rax, SYS_write
    mov edi, 1
    lea rsi, [out_buf]
    add rsi, rbx
    mov rdx, [out_len]
    sub rdx, rbx
    syscall
    test rax, rax
    jg .wrote                        ; short writes continue from the new offset
    cmp rax, -4                      ; -EINTR: retry without losing progress
    je .loop
    jmp wfail                        ; zero or any other error is fatal
.wrote:
    add rbx, rax
    jmp .loop
.done:
    mov qword [out_len], 0
    pop rbx
    ret
out_flush.end_func:

; alloc: rdi = size -> rax = arena bytes. Whole chunks are reserved with one
; cmpxchg on g_resv, so threads only meet at chunk granularity. Clobbers rax,
; rcx, rdx, rdi and nothing else: callers keep cursors in r8/r9/rsi across it
; (load_ignore's buffer cursor and walk_dir's name pointer both did, and a
; chunk reservation that clobbered r8 corrupted them).
    global alloc:function (alloc.end_func - alloc)
alloc:
    cmp rdi, ARENA_SZ                ; no single block can exceed the arena, and
    ja big                           ; a wrapped request would pass the checks
    ; round the request up: tagged item pointers use bit 0, so every block has
    ; to start 8-aligned (the arena base and every chunk are, being page sizes)
    add rdi, 7
    and rdi, -8
    mov rax, [r14+TSTATE.my_top]
    add rax, rdi
    cmp rax, [r14+TSTATE.my_end]
    jbe .have
    mov rdx, rdi
    add rdx, CHUNK
    mov rax, [g_resv]
.retry:
    mov rcx, rax
    add rcx, rdx
    cmp rcx, ARENA_SZ
    jae big
    lock cmpxchg [g_resv], rcx
    jne .retry
    mov rcx, [arena_base]
    add rcx, rax                     ; chunk start
    mov rax, rcx                     ; the block starts there
    mov [r14+TSTATE.my_base], rcx
    add rdx, rcx
    sub rdx, 16                      ; tail guard
    mov [r14+TSTATE.my_end], rdx
    add rcx, rdi                     ; the new top is the chunk start + size,
    jmp .store                       ; not the end of the chunk
.have:
    sub rax, rdi
    lea rcx, [rax+rdi]                ; new top = block start + size
    ; rax = block start, rcx = new top
.store:
    mov [r14+TSTATE.my_top], rcx
    ret
alloc.end_func:

; salloc: rdi = size -> rax = scratch bytes. Stack discipline: walk_dir notes
; sc_top on entry and puts it back on exit, so a directory's names, sort table
; and rules die with its frame. Clobbers rax, rcx, rdi.
    global salloc:function (salloc.end_func - salloc)
salloc:
    cmp rdi, ARENA_SZ                ; as above: a size near 2^64 arrives here if
    ja scratch_full                  ; strlen ever returns one, and wraps the top
    add rdi, 7
    and rdi, -8
    mov rax, [r14+TSTATE.sc_top]
    lea rcx, [rax+rdi]
    cmp rcx, [r14+TSTATE.sc_end]
    ja scratch_full
    mov [r14+TSTATE.sc_top], rcx
    ret
salloc.end_func:

; ig_alloc: rdi = size.  Groups can outlive the frame that loaded their rules,
; so every ignore node/rule array is arena-backed now.
    global ig_alloc:function (ig_alloc.end_func - ig_alloc)
ig_alloc:
    jmp alloc
ig_alloc.end_func:

; get_block -> rax = an empty block owned by this thread. Waits while
; BLK_LIMIT blocks are in flight, unless the writer is waiting on our record.
    global get_block:function (get_block.end_func - get_block)
get_block:
    push rbx
.admit:
    mov ebx, [bp_seq]                ; before the checks, see ev_sleep
    cmp qword [blk_out], BLK_LIMIT
    jb .go
    mov rax, [r14+cur_task]
    cmp rax, [emit_cur]
    je .go
    lock inc dword [bp_waiters]
    lea rdi, [bp_seq]
    mov esi, FUTEX_WAIT_PRIV
    mov edx, ebx
    xor r10d, r10d
    mov eax, SYS_futex
    syscall
    lock dec dword [bp_waiters]
    jmp .admit
.go:
    lock inc qword [blk_out]
    mov rax, [r14+TSTATE.blk_free]
    test rax, rax
    jnz .pop
    mov rcx, [r14+TSTATE.id]
    shl rcx, 6
    lea rdx, [ret_heads]
    add rdx, rcx
    xor eax, eax
    xchg [rdx], rax                  ; take every block the writer returned
    test rax, rax
    jz .fresh
.pop:
    mov rcx, [rax+BLK_NEXT]
    mov [r14+TSTATE.blk_free], rcx
    jmp .init
.fresh:
    mov rdi, BLK_SZ
    call alloc
    mov rcx, [r14+TSTATE.id]
    mov [rax+BLK_OWNER], rcx
.init:
    mov qword [rax+BLK_NEXT], 0
    mov qword [rax+BLK_USED], 0
    pop rbx
    ret
get_block.end_func:

; tolower the byte in al (ASCII only)
%macro TOLOWER 1
    cmp %1, 'A'
    jb %%done
    cmp %1, 'Z'
    ja %%done
    or %1, 0x20
%%done:
%endmacro

; Long-pattern fallback: the scalar loop, used only when pat_len > PAT_BUF.
; rbx = name, r12 = pattern, r13 = length; jumps to name_match.ret.
%macro MATCH_BODY 1
%%outer:
    cmp byte [rbx], 0
    je %%no
    mov rdi, rbx
    mov rsi, r12
    mov rcx, r13
%%inner:
    mov dl, [rdi]
    test dl, dl
    jz %%next
    mov al, [rsi]
%if %1
    TOLOWER dl
    TOLOWER al
%endif
    cmp al, dl
    jne %%next
    inc rdi
    inc rsi
    dec rcx
    jnz %%inner
    mov eax, 1
    jmp .ret
%%next:
    inc rbx
    jmp %%outer
%%no:
    xor eax, eax
    jmp .ret
%endmacro

; name_match: rdi = name, rsi = pattern, rdx = pattern length -> al
; Literal substring search over a 16-byte-padded pattern copy (folded when
; pat_ci is set). Two main regimes:
; - patlen <= 16: PCMPISTRI (SSE4.2 equal-ordered, imm8 0x0C) reports verified
;   matches directly in 16-byte windows stepped by S = 17 - patlen, so the
;   per-window start ranges [b, b+16-patlen] are contiguous. A match is
;   accepted only when it fits inside the window (ECX < S); a match running
;   off the window's end is partial and the next window retries it. ZF=1
;   means the window holds the name's NUL, after which no match can start.
; - patlen > 16: legacy SSE2 candidate-scan with 16-byte verify loop (or scalar
;   loop if patlen > PAT_BUF).
; Both SIMD regimes read at most 15 bytes past the name's NUL, which the
; dirent buffer (followed by igbuf) and the scratch region (16-byte tail guard)
; make safe.
; Clobbers rax, rcx, rdx, rsi, rdi, xmm0-xmm6; keeps r8-r11, r15.
    global name_match:function (name_match.end_func - name_match)
name_match:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    test r13, r13
    jz .yes
    cmp r13, 16
    ja .legacy
    cmp qword [pat_ci], 0
    jne .pc_ci
.pc_cs:
    movdqu xmm1, [r12]
    mov rsi, rbx
    mov edx, 17
    sub edx, r13d
.pc_cs_loop:
    pcmpistri xmm1, [rsi], 0x0c
    jc .pc_cs_match
    jz .no
    add rsi, rdx
    jmp .pc_cs_loop
.pc_cs_match:
    setz al                          ; save "window has the name's NUL"
    cmp ecx, edx                     ; match must fit in this window
    jb .yes
    test al, al
    jnz .no
    add rsi, rdx
    jmp .pc_cs_loop

.pc_ci:
    movdqu xmm3, [r12]
    mov rsi, rbx
    mov edx, 17
    sub edx, r13d
    movdqa xmm4, [c_upper_hi]
    movdqa xmm5, [c_upper_lo]
    movdqa xmm6, [c_fold]
.pc_ci_loop:
    movdqu xmm0, [rsi]
    movdqa xmm1, xmm4
    pcmpgtb xmm1, xmm0
    movdqa xmm2, xmm0
    pcmpgtb xmm2, xmm5
    pand xmm1, xmm2
    pand xmm1, xmm6
    por xmm0, xmm1
    pcmpistri xmm3, xmm0, 0x0c
    jc .pc_ci_match
    jz .no
    add rsi, rdx
    jmp .pc_ci_loop
.pc_ci_match:
    setz al                          ; save "window has the name's NUL"
    cmp ecx, edx                     ; match must fit in this window
    jb .yes
    test al, al
    jnz .no
    add rsi, rdx
    jmp .pc_ci_loop

.legacy:
    cmp r13, PAT_BUF
    ja .long_pat
    cmp qword [pat_ci], 0
    jne .ci
.cs:
    movzx eax, byte [r12]
    movd xmm3, eax
    punpcklbw xmm3, xmm3
    punpcklwd xmm3, xmm3
    pshufd xmm3, xmm3, 0             ; pattern[0] in every byte
    pxor xmm4, xmm4
    xor ecx, ecx
.cs_window:
    movdqu xmm0, [rbx+rcx]
    movdqa xmm1, xmm0
    pcmpeqb xmm1, xmm3
    pmovmskb eax, xmm1               ; candidate start positions
    pcmpeqb xmm0, xmm4
    pmovmskb edx, xmm0               ; NUL positions
    movd xmm6, edx
    test edx, edx
    jz .cs_cand_ready
    bsf esi, edx                    ; candidates must start before the NUL
    lea rdi, [nul_below]
    and eax, [rdi+rsi*4]
.cs_cand_ready:
    test eax, eax
    jz .cs_advance
.cs_cand:
    tzcnt esi, eax
    btr eax, esi
    push rax
    lea rdi, [rbx+rcx]
    add rdi, rsi
    call .verify_cs
    test eax, eax
    pop rax
    jnz .yes
    test eax, eax
    jnz .cs_cand
.cs_advance:
    movd edx, xmm6
    test edx, edx
    jnz .no
    add ecx, 16
    jmp .cs_window
.ci:
    movzx eax, byte [r12]
    or al, 0x20
    movd xmm3, eax
    punpcklbw xmm3, xmm3
    punpcklwd xmm3, xmm3
    pshufd xmm3, xmm3, 0             ; pattern[0] folded, in every byte
    pxor xmm4, xmm4
    xor ecx, ecx
.ci_window:
    movdqu xmm0, [rbx+rcx]
    movdqa xmm1, xmm0
    por xmm1, [c_fold]
    pcmpeqb xmm1, xmm3
    pmovmskb eax, xmm1
    pcmpeqb xmm0, xmm4
    pmovmskb edx, xmm0
    movd xmm6, edx
    test edx, edx
    jz .ci_cand_ready
    bsf esi, edx                    ; candidates must start before the NUL
    lea rdi, [nul_below]
    and eax, [rdi+rsi*4]
.ci_cand_ready:
    test eax, eax
    jz .ci_advance
.ci_cand:
    tzcnt esi, eax
    btr eax, esi
    push rax
    lea rdi, [rbx+rcx]
    add rdi, rsi
    call .verify_ci
    test eax, eax
    pop rax
    jnz .yes
    test eax, eax
    jnz .ci_cand
.ci_advance:
    movd edx, xmm6
    test edx, edx
    jnz .no
    add ecx, 16
    jmp .ci_window

; verify_cs: rdi = candidate start -> al
.verify_cs:
    mov rsi, rdi
    mov rdi, r12
    mov rdx, r13
.vcs_block:
    movdqu xmm0, [rsi]
    movdqu xmm5, [rdi]
    pcmpeqb xmm0, xmm5
    pmovmskb eax, xmm0
    cmp rdx, 16
    jbe .vcs_tail
    cmp eax, 0xffff
    jne .vno
    add rsi, 16
    add rdi, 16
    sub rdx, 16
    jmp .vcs_block
.vcs_tail:
    lea rdi, [lowmask]
    and eax, [rdi+rdx*4]
    cmp eax, [rdi+rdx*4]
    jne .vno
    mov eax, 1
    ret

; verify_ci: rdi = candidate start -> al; folds the name bytes exactly
.verify_ci:
    mov rsi, rdi
    mov rdi, r12
    mov rdx, r13
.vci_block:
    movdqu xmm0, [rsi]
    movdqa xmm1, [c_upper_hi]
    pcmpgtb xmm1, xmm0               ; 0x5b > x
    movdqa xmm2, xmm0
    pcmpgtb xmm2, [c_upper_lo]       ; x > 0x40
    pand xmm1, xmm2
    pand xmm1, [c_fold]
    por xmm0, xmm1                   ; tolower(x)
    movdqu xmm5, [rdi]
    pcmpeqb xmm0, xmm5
    pmovmskb eax, xmm0
    cmp rdx, 16
    jbe .vci_tail
    cmp eax, 0xffff
    jne .vno
    add rsi, 16
    add rdi, 16
    sub rdx, 16
    jmp .vci_block
.vci_tail:
    lea rdi, [lowmask]
    and eax, [rdi+rdx*4]
    cmp eax, [rdi+rdx*4]
    jne .vno
    mov eax, 1
    ret
.vno:
    xor eax, eax
    ret

.long_pat:
    cmp qword [pat_ci], 0
    jne .long_ci
    MATCH_BODY 0
.long_ci:
    MATCH_BODY 1
.no:
    xor eax, eax
    jmp .ret
.yes:
    mov eax, 1
.ret:
    pop r13
    pop r12
    pop rbx
    ret
name_match.end_func:

; The table of a directory holds 16-byte entries {key, name pointer}; two
; metadata bytes precede each pointed-to name. The key is
; the first 8 bytes of the name, byte-swapped into a big-endian integer and
; zero-padded after the NUL, so comparing keys as unsigned integers orders names
; bytewise without touching memory; only names that share their first 8 bytes
; need the names themselves (tie_cmp).

; tie_cmp: rdi, rsi = two names with equal keys -> eax = -1 / 0 / 1 (unsigned
; bytes). pcmpistri with equal-each and negative polarity stops at the first
; mismatching byte of a 16-byte window, and its implicit NUL handling makes a
; name that is a prefix of the other mismatch at its own NUL, so the shorter one
; sorts first. CF reports a mismatch at ecx, ZF reports a NUL in the second
; operand, and SF one in the first: a NUL in rdi alone is still a mismatch and
; takes the CF path, so CF must be tested before ZF. No mismatch and ZF mean
; both names ended there and are equal.
; A load at offset k is only reached while both names have non-NUL bytes through
; k-1, so it starts at or before the shorter name's NUL. arena_put pads every
; record by 16 bytes after the NUL, so a window that starts at or before the NUL
; and runs at most 15 bytes past it stays inside the record, even for a short
; name in the first window at offset 0.
; Clobbers rax, rcx, rdx, xmm0.
    global tie_cmp:function (tie_cmp.end_func - tie_cmp)
tie_cmp:
    xor edx, edx
.loop:
    movdqu xmm0, [rdi+rdx]
    pcmpistri xmm0, [rsi+rdx], 0x18
    jc .diff
    jz .same                         ; equal through a NUL: same name
    add edx, 16
    jmp .loop
.diff:
    add rdx, rcx
    movzx eax, byte [rdi+rdx]
    movzx ecx, byte [rsi+rdx]
    cmp eax, ecx
    ja .gt
    mov eax, -1
    ret
.gt:
    mov eax, 1
    ret
.same:
    xor eax, eax
    ret
tie_cmp.end_func:

; isort: insertion-sort the entries in [r8, r9). Clobbers rax, rcx, rdx, rsi,
; rdi, r10, r11, rbp, r12, xmm0.
    global isort:function (isort.end_func - isort)
isort:
    lea r10, [r8+16]                 ; next entry to insert
.next:
    cmp r10, r9
    jae .done
    mov r11, [r10]                   ; its key
    mov rbp, [r10+8]                 ; its name
    mov r12, r10                     ; the hole
.shift:
    cmp r12, r8
    jbe .place
    mov rax, [r12-16]
    cmp rax, r11
    jb .place                        ; previous key is smaller
    ja .move
    mov rdi, [r12-8]                 ; equal keys: the names decide
    mov rsi, rbp
    call tie_cmp
    test eax, eax
    jle .place
.move:
    mov rax, [r12-16]
    mov [r12], rax
    mov rax, [r12-8]
    mov [r12+8], rax
    sub r12, 16
    jmp .shift
.place:
    mov [r12], r11
    mov [r12+8], rbp
    add r10, 16
    jmp .next
.done:
    ret
isort.end_func:

; merge: left run [r8, r9) and right run [r10, r11) -> ascending at rbp.
; Clobbers rax, rcx, rdx, rsi, rdi, r8, r10, rbp, xmm0.
    global merge:function (merge.end_func - merge)
merge:
.cmp:
    cmp r8, r9
    jae .right_rest
    cmp r10, r11
    jae .left_rest
    mov rax, [r8]
    cmp rax, [r10]
    jb .left
    ja .right
    mov rdi, [r8+8]
    mov rsi, [r10+8]
    call tie_cmp
    test eax, eax
    jg .right
.left:
    mov rax, [r8]
    mov [rbp], rax
    mov rax, [r8+8]
    mov [rbp+8], rax
    add r8, 16
    add rbp, 16
    jmp .cmp
.right:
    mov rax, [r10]
    mov [rbp], rax
    mov rax, [r10+8]
    mov [rbp+8], rax
    add r10, 16
    add rbp, 16
    jmp .cmp
.right_rest:                         ; left is used up: the right tail goes as is
    mov rsi, r10
    mov rcx, r11
    sub rcx, r10
    jmp .copy
.left_rest:
    mov rsi, r8
    mov rcx, r9
    sub rcx, r8
.copy:
    mov rdi, rbp
    rep movsb
    ret
merge.end_func:

; sort_table: sort the rcx entries at r15 by name, bytewise. Up to SORT_RUN
; entries (nearly every directory) go through insertion sort; above that,
; insertion-sorted runs are merged bottom-up through a temporary buffer in
; scratch that is released again before returning. O(n log n), and mostly
; integer compares of cached keys. Preserves rbx, r12-r14; clobbers the rest.
    global sort_table:function (sort_table.end_func - sort_table)
sort_table:
    cmp rcx, 2
    jb .quick
    push rbx
    push rbp
    push r12
    push r13
    sub rsp, 48                      ; [0]=bytes [8]=table [16]=temp [24]=src
    mov rax, rcx                     ; [32]=scratch mark [40]=dst
    shl rax, 4
    mov [rsp], rax
    mov [rsp+8], r15
    cmp rcx, SORT_RUN
    ja .big
    mov r8, r15
    lea r9, [r15+rax]
    call isort
    jmp .out
.big:
    mov rax, [r14+TSTATE.sc_top]
    mov [rsp+32], rax
    mov rdi, [rsp]
    call salloc
    mov [rsp+16], rax
    mov r13, [rsp+8]                 ; 1. insertion-sort each run in place
.runs:
    mov rax, [rsp+8]
    add rax, [rsp]
    cmp r13, rax
    jae .runs_done
    mov r8, r13
    lea r9, [r13+SORT_RUN*16]
    cmp r9, rax
    jbe .run_end
    mov r9, rax
.run_end:
    call isort
    add r13, SORT_RUN*16
    jmp .runs
.runs_done:
    mov rax, [rsp+8]
    mov [rsp+24], rax                ; 2. merge passes: src -> dst, then swap
    mov r13, SORT_RUN*16             ; width of a sorted run, in bytes
.pass:
    cmp r13, [rsp]
    jae .passes_done
    mov rax, [rsp+24]
    mov rdx, [rsp+16]
    cmp rax, [rsp+8]
    je .have_dst
    mov rdx, [rsp+8]                 ; src is the temp buffer: write back
.have_dst:
    mov [rsp+40], rdx
    mov rbx, rax                     ; src cursor
    mov r12, rdx                     ; dst cursor
    mov r15, rax
    add r15, [rsp]                   ; src end
.pair:
    cmp rbx, r15
    jae .pass_done
    mov r8, rbx
    lea r9, [rbx+r13]
    cmp r9, r15
    jbe .left_ok
    mov r9, r15
.left_ok:
    mov r10, r9                      ; right run follows the left one
    lea r11, [r9+r13]
    cmp r11, r15
    jbe .right_ok
    mov r11, r15
.right_ok:
    mov rbp, r12
    call merge
    lea rax, [r13+r13]
    add rbx, rax
    add r12, rax
    jmp .pair
.pass_done:
    mov rax, [rsp+40]
    mov [rsp+24], rax
    add r13, r13
    jmp .pass
.passes_done:
    mov rsi, [rsp+24]
    mov rdi, [rsp+8]
    cmp rsi, rdi
    je .in_place
    mov rcx, [rsp]
    rep movsb                        ; the last pass ended in the temp buffer
.in_place:
    mov rax, [rsp+32]
    mov [r14+TSTATE.sc_top], rax     ; give the temp buffer back
.out:
    add rsp, 48
    pop r13
    pop r12
    pop rbp
    pop rbx
.quick:
    ret
sort_table.end_func:

; -----------------------------------------------------------------------------
; Shell quoting
;
; --quote wraps a printed path so that a pasted line is one shell argument.
; Only a path with a byte outside the bare set is wrapped; the separator never
; is. Bare: A-Z a-z 0-9 . _ + / , : @ % - and every byte >= 0x80, provided the
; first byte is not '-'. A path with none of " $ ` ! \ is double-quoted
; verbatim; otherwise it is single-quoted with every ' written as '\''. Both
; emitters share q_class_path and q_escape, so they cannot disagree.
; -----------------------------------------------------------------------------

; q_class_path: rsi = path, rcx = length -> eax = 0 when every byte is bare,
; 1 when the path needs double quotes, 2 when it needs single quotes; rdx = the
; number of ' bytes (the +3 each in mode 2; 0 in the other modes).
    global q_class_path:function (q_class_path.end_func - q_class_path)
q_class_path:
    xor r8d, r8d                     ; bit 0: needs quotes, bit 1: single
    xor r9d, r9d                     ; apostrophes
    test rcx, rcx
    jz .out
    lea r11, [q_class]
    xor edx, edx                     ; index
    cmp byte [rsi], '-'
    jne .scan
    or r8d, 1                        ; a leading '-' is quoted, not rewritten
.scan:
    movzx r10d, byte [rsi+rdx]
    cmp r10b, 39
    jne .class
    inc r9
.class:
    movzx eax, byte [r11+r10]
    test eax, QC_BARE
    jnz .next
    or r8d, 1
    test eax, QC_SINGLE
    jz .next
    or r8d, 2
.next:
    inc rdx
    cmp rdx, rcx
    jb .scan
.out:
    xor eax, eax
    test r8d, 1
    jz .ret
    mov eax, 1
    test r8d, 2
    jz .ret
    mov eax, 2
.ret:
    mov rdx, r9
    ret
q_class_path.end_func:

; q_escape: rsi = source, rcx = length, rdi = destination (0 = measure only).
; Copies the bytes for the single-quote branch: every ' is written as '\''.
; -> rax = bytes emitted, rdi = the advanced destination.
    global q_escape:function (q_escape.end_func - q_escape)
q_escape:
    push rbx
    push rbp
    push r12
    push r13
    mov rbx, rdi                     ; destination, 0 while measuring
    mov r12, rsi                     ; source
    mov r13, rcx                     ; bytes left
    xor ebp, ebp                     ; bytes emitted
.run:
    test r13, r13
    jz .done
    mov rdi, r12
    mov rcx, r13
    mov al, 39
    repne scasb                      ; find the next ' (the run ends on it)
    mov r8, rdi
    sub r8, r12
    add rbp, r8
    test rbx, rbx
    jz .advanced
    mov rdi, rbx
    mov rsi, r12
    mov rcx, r8
    rep movsb
    mov rbx, rdi
.advanced:
    add r12, r8
    sub r13, r8
    cmp byte [r12-1], 39             ; no ' at all: the whole rest was copied
    jne .run
    add rbp, 3                       ; the copied ' needs the rest of '\''
    test rbx, rbx
    jz .run
    lea rsi, [q_apos_tail]
    mov ecx, 3
    rep movsb
    mov rbx, rdi
    jmp .run
.done:
    mov rax, rbp
    mov rdi, rbx
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
q_escape.end_func:

; -----------------------------------------------------------------------------
; Color rendering
;
; The search filter is untouched: spans are found only here, at render time,
; and only for entries about to be printed with color on. match_next uses the
; same pat_ci/smart-case decision as name_match, so highlighting cannot
; disagree with filtering.
; -----------------------------------------------------------------------------

%define RS_DEST   0                 ; write cursor, 0 while measuring
%define RS_TOTAL  8                 ; bytes the line will occupy
%define RS_CUR    16                ; dword: -1 none, 0 default, 1 cyan, 2 match
%define RS_POS    24                ; next basename offset to scan
%define RS_BASE   32                ; basename start in path_buf
%define RS_MSTART 40                ; current match start
%define RS_MEND   48                ; current match end (exclusive)
%define RS_ESC    56                ; byte: 1 = ' expands to '\'' while copying
%define RS_WRAP   57                ; byte: the quote char, 0 = path unquoted
%define RS_SZ     64

; match_next: rdi = name, rsi = name length, rdx = start offset ->
; rax = start of the next non-overlapping match, rcx = its end, or rax = -1.
; Scans left to right and resumes after a match, so adjacent occurrences merge
; in the renderer. Uses pat_ptr/pat_len/pat_ci exactly like name_match. A
; match whose first or last byte is a UTF-8 continuation byte is skipped: it
; could only come from a non-UTF-8 pattern, and highlighting it would split a
; multibyte sequence. The entry is still printed, just not highlighted there.
; patlen 1..16 uses the same PCMPISTRI scan as name_match: 16-byte windows
; stepped by S = 17 - patlen, imm8 0x0C, so each start is examined exactly
; once. patlen > 16 keeps the scalar loop below. The windows read at most 15
; bytes past the name's NUL, as name_match does; path_buf is followed by other
; TSTATE fields, so that load stays mapped. Clobbers rax, rcx, rdx, rsi, rdi,
; r8, r9, r11 and xmm0-xmm6.
    global match_next:function (match_next.end_func - match_next)
match_next:
    push rbx
    push rbp
    push r12
    push r13
    push r15
    mov rbx, rdi                     ; name
    mov r12, rsi                     ; name length
    mov r13, rdx                     ; candidate start
    mov rbp, [pat_len]
    test rbp, rbp
    jz .none
    cmp rbp, r12
    ja .none
    mov r15, r12
    sub r15, rbp                     ; highest start that can match
    cmp r13, r15
    ja .none                         ; the common "no room left" call
    mov rsi, [pat_ptr]
    cmp rbp, 16
    ja .scalar
    ; pat_ptr is pat_buf here: NUL-terminated at patlen and zero-padded, and
    ; already folded when pat_ci. PCMPISTRI's implicit pattern length reads it.
    movdqu xmm3, [rsi]
    mov edx, 17
    sub edx, ebp                     ; window step S
    xor r9d, r9d                     ; 0 = case-sensitive, 1 = folded
    cmp qword [pat_ci], 0
    jne .ci_setup
.cs_loop:
    cmp r13, r15
    ja .none
    movdqu xmm0, [rbx+r13]
    pcmpistri xmm3, xmm0, 0x0c
    jc .cs_hit
    jz .none                         ; the window holds the name's NUL
    add r13, rdx
    jmp .cs_loop
.cs_hit:
    jz .cs_hit_nul
    cmp ecx, edx                     ; first match must start in this window
    jb .cs_found
    add r13, rdx
    jmp .cs_loop
.cs_hit_nul:
    cmp ecx, edx
    jae .none                        ; a later window can only start later
.cs_found:
    lea r8, [r13+rcx]                ; candidate start
    cmp r8, r15
    ja .none
    jmp .check

.ci_setup:
    movdqa xmm4, [c_upper_hi]
    movdqa xmm5, [c_upper_lo]
    movdqa xmm6, [c_fold]
    mov r9d, 1
.ci_loop:
    cmp r13, r15
    ja .none
    movdqu xmm0, [rbx+r13]
    movdqa xmm1, xmm4
    pcmpgtb xmm1, xmm0               ; 0x5b > x
    movdqa xmm2, xmm0
    pcmpgtb xmm2, xmm5               ; x > 0x40
    pand xmm1, xmm2
    pand xmm1, xmm6
    por xmm0, xmm1                   ; tolower(x), as .verify_ci
    pcmpistri xmm3, xmm0, 0x0c
    jc .ci_hit
    jz .none
    add r13, rdx
    jmp .ci_loop
.ci_hit:
    jz .ci_hit_nul
    cmp ecx, edx
    jb .ci_found
    add r13, rdx
    jmp .ci_loop
.ci_hit_nul:
    cmp ecx, edx
    jae .none
.ci_found:
    lea r8, [r13+rcx]
    cmp r8, r15
    ja .none
    jmp .check

; Both SIMD paths arrive here with r8 = candidate start.
.check:
    movzx r11d, byte [rbx+r8]
    and r11d, 0xc0
    cmp r11d, 0x80
    je .resume
    lea rcx, [r8+rbp]
    cmp rcx, r12
    jae .found
    movzx r11d, byte [rbx+rcx]
    and r11d, 0xc0
    cmp r11d, 0x80
    je .resume
.found:
    mov rax, r8
    jmp .ret
.resume:
    lea r13, [r8+1]
    test r9d, r9d
    jnz .ci_loop
    jmp .cs_loop

.scalar:
    cmp r13, r15
    ja .none
    lea rdi, [rbx+r13]
    mov rdx, rsi
    mov rcx, rbp
.cmp:
    mov al, [rdi]
    mov r8b, [rdx]
    cmp qword [pat_ci], 0
    je .raw
    TOLOWER al
    TOLOWER r8b
.raw:
    cmp al, r8b
    jne .next
    inc rdi
    inc rdx
    dec rcx
    jnz .cmp
    mov rax, r13
    lea rcx, [r13+rbp]
    ; A continuation byte (10xxxxxx) at either edge means the match starts or
    ; ends inside a UTF-8 sequence. Skip it rather than split the sequence.
    movzx r8d, byte [rbx+rax]
    and r8d, 0xc0
    cmp r8d, 0x80
    je .next
    cmp rcx, r12
    jae .ret
    movzx r8d, byte [rbx+rcx]
    and r8d, 0xc0
    cmp r8d, 0x80
    je .next
    jmp .ret
.next:
    inc r13
    jmp .scalar
.none:
    mov rax, -1
.ret:
    pop r15
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
match_next.end_func:

; style_emit: rdi = state, rsi = source, rcx = length, eax = style
; (0 default, 1 cyan, 2 match). Runs are self-contained: when the style
; changes, the previous styled run is closed with ESC[0m and the new one opens
; with its own sequence. With state->dest = 0 it only accumulates the length.
; Neighboring regions with the same style merge because no sequence is emitted.
; With state->esc set, the source bytes are copied through q_escape, so a
; quoted run expands inside its own span.
    global style_emit:function (style_emit.end_func - style_emit)
style_emit:
    push rbx
    push r12
    push r13
    mov rbx, rdi                     ; state
    mov r12, rsi                     ; source
    mov r13, rcx                     ; length
    mov r8d, eax                     ; new style
    cmp r8d, [rbx+RS_CUR]
    je .copy
    mov ecx, [rbx+RS_CUR]
    test ecx, ecx
    jle .open
    add qword [rbx+RS_TOTAL], 4
    mov rdi, [rbx+RS_DEST]
    test rdi, rdi
    jz .open
    lea rsi, [seq_reset]
    mov ecx, 4
    rep movsb
    mov [rbx+RS_DEST], rdi
.open:
    test r8d, r8d
    jz .set
    cmp r8d, 1
    jne .open_match
    lea rsi, [seq_cyan]
    mov ecx, 5
    jmp .open_do
.open_match:
    lea rsi, [seq_match]
    mov ecx, 6
.open_do:
    add [rbx+RS_TOTAL], rcx
    mov rdi, [rbx+RS_DEST]
    test rdi, rdi
    jz .set
    rep movsb
    mov [rbx+RS_DEST], rdi
.set:
    mov [rbx+RS_CUR], r8d
.copy:
    test r13, r13
    jz .done
    cmp byte [rbx+RS_ESC], 0
    jne .copy_escaped
    add [rbx+RS_TOTAL], r13
    mov rdi, [rbx+RS_DEST]
    test rdi, rdi
    jz .done
    mov rsi, r12
    mov rcx, r13
    rep movsb
    mov [rbx+RS_DEST], rdi
    jmp .done
.copy_escaped:                       ; the single-quote branch: escape the run
    mov rdi, [rbx+RS_DEST]
    mov rsi, r12
    mov rcx, r13
    call q_escape                    ; -> rax = bytes, rdi = new destination
    add [rbx+RS_TOTAL], rax
    mov [rbx+RS_DEST], rdi
.done:
    pop r13
    pop r12
    pop rbx
    ret
style_emit.end_func:

; style_close: rdi = state. Close an open styled run, if any.
    global style_close:function (style_close.end_func - style_close)
style_close:
    mov eax, [rdi+RS_CUR]
    test eax, eax
    jle .done
    add qword [rdi+RS_TOTAL], 4
    mov r8, rdi
    mov rdi, [r8+RS_DEST]
    test rdi, rdi
    jz .set
    lea rsi, [seq_reset]
    mov ecx, 4
    rep movsb
    mov [r8+RS_DEST], rdi
.set:
    mov dword [r8+RS_CUR], 0
.done:
    ret
style_close.end_func:

; render_entry: rdi = path length, rsi = is dir, rdx = destination (0 = measure)
; -> rax = payload length. Splits path_buf into the directory prefix and the
; basename, emits cyan prefix, highlights basename match spans, makes the whole
; directory name (trailing '/') cyan, and ends with the separator. Writes the
; original path bytes; no second copy of the path is built. With quote_on the
; whole path, trailing '/' included, is wrapped in " or ' outside the styled
; runs, and in the ' branch each ' inside a run expands to '\''.
    global render_entry:function (render_entry.end_func - render_entry)
render_entry:
    push rbx
    push rbp
    push r12
    push r13
    push r15
    sub rsp, RS_SZ
    mov r15, rsp                     ; state
    mov [r15+RS_DEST], rdx
    mov qword [r15+RS_TOTAL], 0
    mov dword [r15+RS_CUR], -1
    mov byte [r15+RS_ESC], 0
    mov byte [r15+RS_WRAP], 0
    mov rbx, rdi                     ; path length
    mov r12, rsi                     ; is dir

    ; quoting wraps the whole path, so decide the branch and open it first
    cmp byte [quote_on], 0
    je .scan_base
    lea rsi, [r14+path_buf]
    mov rcx, rbx
    call q_class_path
    test eax, eax
    jz .scan_base
    mov byte [r15+RS_WRAP], '"'
    cmp eax, 2
    jne .wrap_open
    mov byte [r15+RS_WRAP], 39
.wrap_open:
    mov rdi, r15
    lea rsi, [r15+RS_WRAP]
    mov ecx, 1
    xor eax, eax
    call style_emit                  ; the opening quote is never escaped
    cmp byte [r15+RS_WRAP], 39
    jne .scan_base
    mov byte [r15+RS_ESC], 1
.scan_base:
    ; basename starts after the last '/'
    xor eax, eax
    xor ecx, ecx
    lea rdx, [r14+path_buf]
.scan:
    cmp rcx, rbx
    jae .scanned
    cmp byte [rdx+rcx], '/'
    jne .scan_next
    lea rax, [rcx+1]
.scan_next:
    inc rcx
    jmp .scan
.scanned:
    mov [r15+RS_BASE], rax

    ; the directory prefix, if any, is one cyan run
    test rax, rax
    jz .name
    mov rdi, r15
    lea rsi, [r14+path_buf]
    mov rcx, rax
    mov eax, 1
    call style_emit

.name:
    mov qword [r15+RS_POS], 0
.name_loop:
    lea rdi, [r14+path_buf]
    add rdi, [r15+RS_BASE]
    mov rsi, rbx
    sub rsi, [r15+RS_BASE]
    mov rdx, [r15+RS_POS]
    call match_next
    cmp rax, -1
    je .no_more
    mov [r15+RS_MSTART], rax
    mov [r15+RS_MEND], rcx

    ; default/cyan bytes before the match
    mov rdx, [r15+RS_POS]
    cmp rax, rdx
    jbe .emit_match
    mov rcx, rax
    sub rcx, rdx
    lea rsi, [r14+path_buf]
    add rsi, [r15+RS_BASE]
    add rsi, rdx
    mov eax, 0
    test r12, r12
    jz .pre_style
    mov eax, 1
.pre_style:
    mov rdi, r15
    call style_emit

.emit_match:
    mov r8, [r15+RS_MSTART]
    mov r9, [r15+RS_MEND]
    mov rcx, r9
    sub rcx, r8
    lea rsi, [r14+path_buf]
    add rsi, [r15+RS_BASE]
    add rsi, r8
    mov [r15+RS_POS], r9             ; before the call: r9 is caller-saved
    mov rdi, r15
    mov eax, 2
    call style_emit
    jmp .name_loop

.no_more:
    ; the rest of the basename
    mov rdx, [r15+RS_POS]
    mov rcx, rbx
    sub rcx, [r15+RS_BASE]
    cmp rdx, rcx
    jae .after_name
    sub rcx, rdx
    lea rsi, [r14+path_buf]
    add rsi, [r15+RS_BASE]
    add rsi, rdx
    mov eax, 0
    test r12, r12
    jz .rest_style
    mov eax, 1
.rest_style:
    mov rdi, r15
    call style_emit

.after_name:
    ; directory results carry the trailing '/' in the cyan run
    test r12, r12
    jz .wrap_close
    lea rsi, [slash]
    mov rdi, r15
    mov ecx, 1
    mov eax, 1
    call style_emit

.wrap_close:
    ; the closing quote is outside the styled runs; the separator is never
    ; quoted, so the escape stops before it
    cmp byte [r15+RS_WRAP], 0
    je .separator
    mov byte [r15+RS_ESC], 0         ; the closing quote is never escaped
    mov rdi, r15
    lea rsi, [r15+RS_WRAP]
    mov ecx, 1
    xor eax, eax
    call style_emit

.separator:
    mov rdi, r15
    lea rsi, [sep_buf]
    mov rcx, [sep_len]
    xor eax, eax
    call style_emit
    mov rdi, r15
    call style_close
    mov rax, [r15+RS_TOTAL]
    add rsp, RS_SZ
    pop r15
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
render_entry.end_func:

; json_escape: rdi = source, rcx = length, rdx = destination (0 = measure).
; -> rax = escaped length; when writing, rdx = destination end. A run of plain
; ASCII copies in one go; the JSON metacharacters and control bytes are escaped
; as JSON requires. Well-formed UTF-8 passes through byte-for-byte, and each byte
; of an invalid sequence becomes U+FFFD (EF BF BD), so the output is always
; valid JSON. Clobbers rax, rcx, rdx, rdi, rsi and r8-r11; rbx, rbp, r12 and
; r13 are preserved.
    global json_escape:function (json_escape.end_func - json_escape)
json_escape:
    push rbx
    push rbp
    push r12
    push r13
    mov rbx, rdi                     ; source
    mov r12, rcx                     ; remaining
    mov rbp, rdx                     ; destination, 0 = measure
    xor r13, r13                     ; escaped length
.loop:
    test r12, r12
    jz .done
    ; a run of plain ASCII copies in one go
    xor ecx, ecx
.scan:
    cmp rcx, r12
    jae .run
    movzx eax, byte [rbx+rcx]
    cmp al, 0x20
    jb .run
    cmp al, 34                       ; '"'
    je .run
    cmp al, 92                       ; '\'
    je .run
    cmp al, 0x80
    jae .run
    inc rcx
    jmp .scan
.run:
    test rcx, rcx
    jz .special
    mov r11, rcx
    test rbp, rbp
    jz .run_count
    mov rdi, rbp
    mov rsi, rbx
    rep movsb
    mov rbp, rdi
.run_count:
    add r13, r11
    add rbx, r11
    sub r12, r11
    jmp .loop
.special:
    movzx eax, byte [rbx]
    cmp al, 0x20
    jb .control
    cmp al, 34
    je .quote
    cmp al, 92
    je .backslash
    jmp .utf8
.quote:
    mov al, 92
    mov ah, 34
    call .emit2
    jmp .advance1
.backslash:
    mov al, 92
    mov ah, 92
    call .emit2
    jmp .advance1
.control:
    cmp al, 8
    je .esc_b
    cmp al, 9
    je .esc_t
    cmp al, 10
    je .esc_n
    cmp al, 12
    je .esc_f
    cmp al, 13
    je .esc_r
    ; any other byte below 0x20: \u00XX with lowercase hex
    mov r8b, al
    mov al, 92
    mov ah, 'u'
    call .emit2
    mov al, '0'
    mov ah, '0'
    call .emit2
    movzx eax, r8b
    mov r9d, eax
    shr eax, 4
    call .hex
    mov r10b, al
    mov eax, r9d
    and eax, 15
    call .hex
    mov ah, al
    mov al, r10b
    call .emit2
    jmp .advance1
.esc_b:
    mov al, 92
    mov ah, 'b'
    call .emit2
    jmp .advance1
.esc_t:
    mov al, 92
    mov ah, 't'
    call .emit2
    jmp .advance1
.esc_n:
    mov al, 92
    mov ah, 'n'
    call .emit2
    jmp .advance1
.esc_f:
    mov al, 92
    mov ah, 'f'
    call .emit2
    jmp .advance1
.esc_r:
    mov al, 92
    mov ah, 'r'
    call .emit2
    jmp .advance1
.utf8:
    cmp al, 0xC2
    jb .invalid
    cmp al, 0xDF
    jbe .seq2
    cmp al, 0xEF
    jbe .seq3
    cmp al, 0xF4
    jbe .seq4
    jmp .invalid
.seq2:
    cmp r12, 2
    jb .invalid
    movzx ecx, byte [rbx+1]
    cmp cl, 0x80
    jb .invalid
    cmp cl, 0xBF
    ja .invalid
    mov r11d, 2
    jmp .copy_seq
.seq3:
    cmp r12, 3
    jb .invalid
    movzx ecx, byte [rbx+1]
    cmp al, 0xE0
    jne .s3_not_e0
    cmp cl, 0xA0
    jb .invalid
    cmp cl, 0xBF
    ja .invalid
    jmp .s3_tail
.s3_not_e0:
    cmp al, 0xED
    jne .s3_plain
    cmp cl, 0x80
    jb .invalid
    cmp cl, 0x9F
    ja .invalid
    jmp .s3_tail
.s3_plain:
    cmp cl, 0x80
    jb .invalid
    cmp cl, 0xBF
    ja .invalid
.s3_tail:
    movzx ecx, byte [rbx+2]
    cmp cl, 0x80
    jb .invalid
    cmp cl, 0xBF
    ja .invalid
    mov r11d, 3
    jmp .copy_seq
.seq4:
    cmp r12, 4
    jb .invalid
    movzx ecx, byte [rbx+1]
    cmp al, 0xF0
    jne .s4_not_f0
    cmp cl, 0x90
    jb .invalid
    cmp cl, 0xBF
    ja .invalid
    jmp .s4_tail
.s4_not_f0:
    cmp al, 0xF4
    jne .s4_plain
    cmp cl, 0x80
    jb .invalid
    cmp cl, 0x8F
    ja .invalid
    jmp .s4_tail
.s4_plain:
    cmp cl, 0x80
    jb .invalid
    cmp cl, 0xBF
    ja .invalid
.s4_tail:
    movzx ecx, byte [rbx+2]
    cmp cl, 0x80
    jb .invalid
    cmp cl, 0xBF
    ja .invalid
    movzx ecx, byte [rbx+3]
    cmp cl, 0x80
    jb .invalid
    cmp cl, 0xBF
    ja .invalid
    mov r11d, 4
.copy_seq:
    test rbp, rbp
    jz .copy_count
    mov rdi, rbp
    mov rsi, rbx
    mov rcx, r11
    rep movsb
    mov rbp, rdi
.copy_count:
    add r13, r11
    add rbx, r11
    sub r12, r11
    jmp .loop
.invalid:
    test rbp, rbp
    jz .invalid_count
    mov byte [rbp], 0xEF
    mov byte [rbp+1], 0xBF
    mov byte [rbp+2], 0xBD
    add rbp, 3
.invalid_count:
    add r13, 3
.advance1:
    inc rbx
    dec r12
    jmp .loop
.emit2:
    test rbp, rbp
    jz .emit2_count
    mov [rbp], al
    mov [rbp+1], ah
    add rbp, 2
.emit2_count:
    add r13, 2
    ret
.hex:
    cmp al, 10
    jb .hex_digit
    add al, 'a' - 10
    ret
.hex_digit:
    add al, '0'
    ret
.done:
    mov rax, r13
    mov rdx, rbp
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
json_escape.end_func:

; json_entry: rdi = path length, rsi = resolved d_type, rdx = destination
; (0 = measure). The path bytes themselves come from [r14+path_buf], so r14
; must be the task state. -> rax = payload length. Writes
; {"path":"<escaped>","type":"<kind>"} followed by sep_buf, using json_escape
; for both the measure and the write pass so the two lengths always agree.
    global json_entry:function (json_entry.end_func - json_entry)
json_entry:
    push rbx
    push rbp
    push r12
    push r13
    push r15
    mov rbx, rdi                     ; path length
    mov rbp, rdx                     ; destination, 0 = measure
    mov r12, rsi                     ; resolved d_type
    lea r13, [json_other]
    mov r15d, 5
    cmp r12b, DT_REG
    jne .t_dir
    lea r13, [json_file]
    mov r15d, 4
    jmp .t_done
.t_dir:
    cmp r12b, DT_DIR
    jne .t_lnk
    lea r13, [json_dir]
    mov r15d, 3
    jmp .t_done
.t_lnk:
    cmp r12b, DT_LNK
    jne .t_done
    lea r13, [json_symlink]
    mov r15d, 7
.t_done:
    test rbp, rbp
    jz .measure
    mov rdi, rbp
    lea rsi, [json_prefix]
    mov ecx, 9
    rep movsb
    lea rdi, [r14+path_buf]
    mov rcx, rbx
    lea rdx, [rbp+9]
    call json_escape
    mov rdi, rdx                     ; destination after the escaped path
    lea rsi, [json_mid]
    mov ecx, 10
    rep movsb
    mov rsi, r13
    mov rcx, r15
    rep movsb
    lea rsi, [json_suffix]
    mov ecx, 2
    rep movsb
    lea rsi, [sep_buf]
    mov rcx, [sep_len]
    rep movsb
    mov rax, rdi
    sub rax, rbp
    jmp .done
.measure:
    lea rdi, [r14+path_buf]
    mov rcx, rbx
    xor edx, edx
    call json_escape
    add rax, 9 + 10 + 2
    add rax, r15
    add rax, [sep_len]
.done:
    pop r15
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
json_entry.end_func:

; print_entry: rdi = path length, rsi = resolved d_type. Appends
; "path[/]SEP" straight into the current record's last block (a new block when
; the line does not fit)
; and publishes it by bumping BLK_USED; the writer may be reading that block now.
; A group's walk opens a text record on its first line; the record is linked
; into the group before its first block is requested.  SEP is sep_buf[0..sep_len)
; and may contain NUL. While limit_mode is set, the bytes written to the block
; are a frame: a u16 little-endian payload length followed by the payload
; "path[/]SEP". Frames are internal to the block; BLK_USED counts framed bytes,
; a frame never spans blocks, and it is published only after the whole frame.
; With color_on, the payload is rendered by render_entry instead: the plain
; length is measured first so the block-room decision stays exact. With
; quote_on, the payload is the quoted path, so its length is the quoted one.
; With jsonl_mode, the payload is one JSON object rendered by json_entry, and
; is_dir is derived from d_type rather than passed in. An entry below the
; lower depth bound (depth_min) returns immediately and writes nothing.
    global print_entry:function (print_entry.end_func - print_entry)
print_entry:
    mov rax, [depth_min]
    cmp qword [r14+f_deep], rax
    jb .skip_depth                   ; below the lower bound: not a result
    inc qword [r14+TSTATE.st_emit]
    push rbx
    push rbp
    push r12
    push r13
    push r15
    mov rbx, rdi                     ; path length
    mov r13, rsi                     ; resolved d_type
    xor r15d, r15d                   ; is_dir
    cmp r13b, DT_DIR
    sete r15b
    cmp byte [jsonl_mode], 0
    jne .json_len
    cmp byte [color_on], 0
    jne .color_len
    cmp byte [quote_on], 0
    jne .quoted_len
.plain_len:
    lea r12, [rbx+r15]               ; payload length: path + '/' + separator
    add r12, [sep_len]
    jmp .len_ready
.quoted_len:
    lea rsi, [r14+path_buf]
    mov rcx, rbx
    call q_class_path                ; eax = branch, rdx = apostrophes
    test eax, eax
    jz .plain_len                    ; only bare bytes: nothing to wrap
    lea r12, [rbx+r15]               ; path + '/' + two quote bytes
    add r12, [sep_len]
    add r12, 2
    cmp eax, 2
    jne .len_ready
    lea rax, [rdx+rdx*2]             ; each ' is '\'': three extra bytes
    add r12, rax
    jmp .len_ready
.color_len:
    mov rdi, rbx
    mov rsi, r15
    xor edx, edx                     ; measure only
    call render_entry
    mov r12, rax
    jmp .len_ready
.json_len:
    mov rdi, rbx
    mov rsi, r13
    xor edx, edx                     ; measure only
    call json_entry
    mov r12, rax
.len_ready:
    cmp qword [r14+cur_task], 0
    jne .rec
    call new_text_record
.rec:
    mov rdx, [r14+cur_blk]
    test rdx, rdx
    jz .newblk
    mov rcx, r12                     ; frame length: payload + optional u16 header
    cmp qword [limit_mode], 0
    je .have_frame_len
    add rcx, 2
.have_frame_len:
    add rcx, [rdx+BLK_USED]
    cmp rcx, BLK_DATA
    jbe .room
.newblk:
    call get_block
    mov rdx, [r14+cur_blk]
    test rdx, rdx
    jz .first
    mov [rdx+BLK_NEXT], rax          ; the full block's USED is final: link
    jmp .linked
.first:
    mov rcx, [r14+cur_task]
    mov [rcx+REC_HEAD], rax
.linked:
    mov [r14+cur_blk], rax
    mov rdx, rax
.room:
    mov rbp, rdx                     ; the block that receives the frame
    mov rdi, [rdx+BLK_USED]
    lea rdi, [rdx+rdi+BLK_HDR]       ; where the line goes
    cmp qword [limit_mode], 0
    je .payload
    mov rax, r12                     ; u16 little-endian payload length
    mov [rdi], al
    shr rax, 8
    mov [rdi+1], al
    add rdi, 2
.payload:
    cmp byte [jsonl_mode], 0
    jne .jsoned
    cmp byte [color_on], 0
    jne .colored
    cmp byte [quote_on], 0
    je .plain_copy
    lea rsi, [r14+path_buf]
    mov rcx, rbx
    call q_class_path                ; the same branch the length used
    test eax, eax
    jz .plain_copy                   ; only bare bytes: nothing to wrap
    mov dl, '"'
    cmp eax, 2
    jne .q_open
    mov dl, 39
.q_open:
    mov [rdi], dl
    inc rdi
    push rdx                         ; the wrapper, kept across the escape
    lea rsi, [r14+path_buf]
    mov rcx, rbx
    cmp eax, 2
    jne .q_body
    call q_escape                    ; every ' becomes '\''
    jmp .q_slash
.q_body:
    rep movsb
.q_slash:
    pop rdx
    test r15, r15
    jz .q_close
    mov byte [rdi], '/'
    inc rdi
.q_close:
    mov [rdi], dl
    inc rdi
    jmp .sep
.plain_copy:
    lea rsi, [r14+path_buf]
    mov rcx, rbx
    rep movsb
    test r15, r15
    jz .sep
    mov byte [rdi], '/'
    inc rdi
    jmp .sep
.colored:
    mov rdx, rdi                     ; write at the payload position
    mov rdi, rbx
    mov rsi, r15
    call render_entry
    jmp .publish
.jsoned:
    mov rdx, rdi                     ; write at the payload position
    mov rdi, rbx
    mov rsi, r13
    call json_entry
    jmp .publish
.sep:
    mov rax, [sep_len]
    cmp rax, 1
    jne .sep_multi
    mov al, [sep_buf]                ; newline/NUL and other short fast path
    mov byte [rdi], al
    jmp .publish
.sep_multi:
    lea rsi, [sep_buf]
    mov rcx, rax
    rep movsb
.publish:
    mov rcx, r12
    cmp qword [limit_mode], 0
    je .publish_plain
    add rcx, 2
.publish_plain:
    add [rbp+BLK_USED], rcx          ; publish only after the complete frame
    pop r15
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
.skip_depth:
    inc qword [r14+TSTATE.st_depth]
    ret
print_entry.end_func:

; append_item: rdi = owning group, rsi = item, edx = 1 for a GRP, 0 for a REC.
; Publishes one link at the end of the group's item list.  The item's NEXT is
; cleared before the link becomes visible.
    global append_item:function (append_item.end_func - append_item)
append_item:
    mov r8, rsi
    or r8, rdx                       ; tagged item
    test edx, edx
    jz .rec_item
    mov qword [rsi+GRP_ITEM_NEXT], 0
    jmp .next_ready
.rec_item:
    mov qword [rsi+REC_NEXT], 0
.next_ready:
    mov rax, [rdi+GRP_LAST]
    test rax, rax
    jz .first
    mov rcx, rax
    and rcx, -2
    test al, 1
    jz .old_rec
    mov [rcx+GRP_ITEM_NEXT], r8
    jmp .last
.old_rec:
    mov [rcx+REC_NEXT], r8
    jmp .last
.first:
    mov [rdi+GRP_FIRST], r8
.last:
    mov [rdi+GRP_LAST], r8
    jmp notify_ev
append_item.end_func:

; new_text_record: the walking thread starts a record for its own lines
    global new_text_record:function (new_text_record.end_func - new_text_record)
new_text_record:
    push rbx
    mov rdi, REC_SZ
    call alloc
    mov rbx, rax
    mov qword [rbx+REC_HEAD], 0
    mov dword [rbx+REC_DONE], 0
    mov rdi, [r14+cur_grp]
    mov rsi, rbx
    xor edx, edx
    call append_item
    mov [r14+cur_task], rbx
    mov qword [r14+cur_blk], 0
    pop rbx
    ret
new_text_record.end_func:


    global die:function (die.end_func - die)
die:                                 ; rsi, rdx = message; exits 1
    cmp qword [err_path], 0
    je .write
    ; Inside the config file the message becomes "zfind: PATH[:LINE]: text":
    ; its own "zfind: " (7 bytes) is replaced by the prefix built here.
    mov r8, rsi
    mov r9, rdx
    lea rdi, [err_buf]
    lea rsi, [e_pfx]
    mov ecx, 7
    rep movsb
    mov rsi, [err_path]
    xor ecx, ecx
.plen:                               ; path length, capped to what err_buf holds
    cmp ecx, PATH_MAX
    jae .pcopy
    cmp byte [rsi+rcx], 0
    je .pcopy
    inc ecx
    jmp .plen
.pcopy:
    rep movsb
    mov rax, [err_line]
    test rax, rax
    jz .colon
    mov byte [rdi], ':'
    inc rdi
    xor ecx, ecx
    mov r10d, 10
.dig:                                ; decimal digits, pushed least significant first
    xor edx, edx
    div r10
    add dl, '0'
    push rdx
    inc ecx
    test rax, rax
    jnz .dig
.pop:
    pop rax
    stosb
    dec ecx
    jnz .pop
.colon:
    mov word [rdi], ': '
    add rdi, 2
    lea rsi, [r8+7]
    lea rcx, [r9-7]
    rep movsb
    lea rsi, [err_buf]
    mov rdx, rdi
    sub rdx, rsi
.write:
    mov rdi, 2
    mov rax, SYS_write
    syscall
    mov rax, SYS_exit_group          ; exit_group: the workers die with us
    mov rdi, 1
    syscall
die.end_func:

; append_quoted: rsi = NUL-terminated token, rdi = destination, rdx = one past
; the usable destination. Copies the token inside a single-quoted shell word,
; spelling ' as '\'' so the bytes survive, and stops before rdx so the caller's
; closing quote and suffix still fit.
    global append_quoted:function (append_quoted.end_func - append_quoted)
append_quoted:
.loop:
    cmp rdi, rdx
    jae .ret
    mov al, [rsi]
    test al, al
    jz .ret
    cmp al, 0x27                     ; '
    jne .plain
    lea rax, [rdi+4]
    cmp rax, rdx
    ja .ret
    mov dword [rdi], 0x27275c27      ; '\''
    add rdi, 4
    inc rsi
    jmp .loop
.plain:
    mov [rdi], al
    inc rdi
    inc rsi
    jmp .loop
.ret:
    ret
append_quoted.end_func:

; errno_name: edi = positive errno -> rax = symbolic name, rdx = length
    global errno_name:function (errno_name.end_func - errno_name)
errno_name:
    lea rax, [errno_table]
.loop:
    lea rcx, [errno_table_end]
    cmp rax, rcx
    jae .unknown
    cmp dword [rax+8], edi
    je .found
    add rax, 16
    jmp .loop
.found:
    mov edx, [rax+12]
    mov rax, [rax]
    ret
.unknown:
    lea rax, [errno_e_unknown]
    mov edx, errno_e_unknown_e - errno_e_unknown
    ret
errno_name.end_func:

; fail_errbuf: rdi = one past the message in err_buf; write stderr and exit 1
    global fail_errbuf:function (fail_errbuf.end_func - fail_errbuf)
fail_errbuf:
    lea rsi, [err_buf]
    mov rdx, rdi
    sub rdx, rsi
    mov edi, 2
    mov eax, SYS_write
    syscall
    mov edi, 1
    mov eax, SYS_exit_group
    syscall
fail_errbuf.end_func:

; ignore_limit_error: rsi = message prefix, rdx = its length; appends the
; quoted path from this thread's TSTATE.ig_path into its private igbuf. The
; first thread claims the write; others wait for its exit_group so only one
; line reaches stderr.
    global ignore_limit_error:function (ignore_limit_error.end_func - ignore_limit_error)
ignore_limit_error:
    mov eax, 1
    xchg [ign_err_claim], eax
    test eax, eax
    jnz .wait
    lea rdi, [r14+TSTATE.igbuf]
    mov rcx, rdx
    rep movsb
    lea rsi, [r14+TSTATE.ig_path]
.path:
    mov al, [rsi]
    test al, al
    jz .quote
    mov [rdi], al
    inc rdi
    inc rsi
    jmp .path
.quote:
    mov word [rdi], 0x0a27           ; "'\n"
    add rdi, 2
    lea rsi, [r14+TSTATE.igbuf]
    mov rdx, rdi
    sub rdx, rsi
    mov edi, 2
    mov eax, SYS_write
    syscall
    mov edi, 1
    mov eax, SYS_exit_group
    syscall
.wait:
    mov eax, SYS_futex
    lea rdi, [ign_err_claim]
    mov esi, FUTEX_WAIT_PRIV
    mov edx, 1
    xor r10d, r10d
    syscall
    cmp rax, -4                      ; -EINTR: retry the futex wait
    je .wait
.spin:                               ; unexpected error: claim stays 1 until exit
    pause
    jmp .spin
ignore_limit_error.end_func:

; die_unexpected: rdi = token; exits 1.
    global die_unexpected:function (die_unexpected.end_func - die_unexpected)
die_unexpected:
    push rbx
    mov rbx, rdi
    lea rdi, [err_buf]
    lea rsi, [e_unexp_arg]
    mov ecx, e_unexp_arg_e - e_unexp_arg
    rep movsb
    mov rsi, rbx
    lea rdx, [err_buf + PATH_MAX + 512 - 32]
    call append_quoted
    mov byte [rdi], 0x27
    inc rdi
    mov byte [rdi], 10
    inc rdi
    jmp fail_errbuf
die_unexpected.end_func:

; die_start_path: rdi = path, esi = 0 does not exist, 1 not a directory,
; 2 too long, 3 cannot open, 4 cannot read. edx = positive errno for 3 and 4.
    global die_start_path:function (die_start_path.end_func - die_start_path)
die_start_path:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    lea rdi, [err_buf]
    cmp r12d, 3
    jae .cannot
    lea rsi, [e_start_path]
    mov ecx, e_start_path_e - e_start_path
    rep movsb
    mov rsi, rbx
    lea rdx, [err_buf + PATH_MAX + 512 - 32]
    call append_quoted
    mov byte [rdi], 0x27
    inc rdi
    mov byte [rdi], ' '
    inc rdi
    cmp r12d, 0
    je .m0
    cmp r12d, 1
    je .m1
    lea rsi, [e_too_long]
    mov ecx, e_too_long_e - e_too_long
    rep movsb
    jmp .newline
.m0:
    lea rsi, [e_not_exist]
    mov ecx, e_not_exist_e - e_not_exist
    rep movsb
    jmp .newline
.m1:
    lea rsi, [e_not_dir]
    mov ecx, e_not_dir_e - e_not_dir
    rep movsb
    jmp .newline
.cannot:
    cmp r12d, 3
    jne .read
    lea rsi, [e_cannot_open]
    mov ecx, e_cannot_open_e - e_cannot_open
    jmp .cannot_prefix
.read:
    lea rsi, [e_cannot_read]
    mov ecx, e_cannot_read_e - e_cannot_read
.cannot_prefix:
    rep movsb
    lea rsi, [e_start_path_mid]
    mov ecx, e_start_path_mid_e - e_start_path_mid
    rep movsb
    mov rsi, rbx
    lea rdx, [err_buf + PATH_MAX + 512 - 32]
    call append_quoted
    mov byte [rdi], 0x27
    inc rdi
    mov byte [rdi], ' '
    inc rdi
    mov byte [rdi], '('
    inc rdi
    mov r8, rdi
    mov edi, r13d
    call errno_name
    mov rsi, rax
    mov rcx, rdx
    mov rdi, r8
    rep movsb
    mov byte [rdi], ')'
    inc rdi
.newline:
    mov byte [rdi], 10
    inc rdi
    jmp fail_errbuf
die_start_path.end_func:

wfail:
    lea rsi, [e_write]
    mov rdx, e_write_e - e_write
    jmp die

bad_args:
    lea rsi, [e_arg]
    mov rdx, e_arg_e - e_arg
    jmp die

bad_path_missing:
    lea rsi, [e_path_missing]
    mov rdx, e_path_missing_e - e_path_missing
    jmp die

bad_path_empty:
    lea rsi, [e_path_empty]
    mov rdx, e_path_empty_e - e_path_empty
    jmp die

bad_path_repeat:
    lea rsi, [e_path_repeat]
    mov rdx, e_path_repeat_e - e_path_repeat
    jmp die

bad_path_resolve:
    lea rsi, [e_path_resolve]
    mov rdx, e_path_resolve_e - e_path_resolve
    jmp die

bad_limit:
    lea rsi, [e_limit]
    mov rdx, e_limit_e - e_limit
    jmp die

bad_depth:
    lea rsi, [e_depth]
    mov rdx, e_depth_e - e_depth
    jmp die

bad_depth_missing:
    lea rsi, [e_depth_missing]
    mov rdx, e_depth_missing_e - e_depth_missing
    jmp die

bad_sep_missing:
    lea rsi, [e_sep_missing]
    mov rdx, e_sep_missing_e - e_sep_missing
    jmp die

bad_sep_empty:
    lea rsi, [e_sep_empty]
    mov rdx, e_sep_empty_e - e_sep_empty
    jmp die

bad_sep_escape:
    lea rsi, [e_sep_escape]
    mov rdx, e_sep_escape_e - e_sep_escape
    jmp die

bad_sep_incomplete:
    lea rsi, [e_sep_incomplete]
    mov rdx, e_sep_incomplete_e - e_sep_incomplete
    jmp die

bad_sep_long:
    lea rsi, [e_sep_long]
    mov rdx, e_sep_long_e - e_sep_long
    jmp die

bad_jsonl_sep:
    lea rsi, [e_jsonl_sep]
    mov rdx, e_jsonl_sep_e - e_jsonl_sep
    jmp die

bad_excl_missing:
    lea rsi, [e_excl_missing]
    mov rdx, e_excl_missing_e - e_excl_missing
    jmp die

bad_excl_empty:
    lea rsi, [e_excl_empty]
    mov rdx, e_excl_empty_e - e_excl_empty
    jmp die

bad_excl_slash:
    lea rsi, [e_excl_slash]
    mov rdx, e_excl_slash_e - e_excl_slash
    jmp die

bad_excl_full:
    lea rsi, [e_excl_full]
    mov rdx, e_excl_full_e - e_excl_full
    jmp die

bad_type:
    lea rsi, [e_type]
    mov rdx, e_type_e - e_type
    jmp die

bad_xtype:
    lea rsi, [e_xtype]
    mov rdx, e_xtype_e - e_xtype
    jmp die

bad_conflict:
    lea rsi, [e_conflict]
    mov rdx, e_conflict_e - e_conflict
    jmp die

bad_color:
    lea rsi, [e_color]
    mov rdx, e_color_e - e_color
    jmp die

bad_color_cfg:
    lea rsi, [e_color_cfg]
    mov rdx, e_color_cfg_e - e_color_cfg
    jmp die

bad_quote:
    lea rsi, [e_quote]
    mov rdx, e_quote_e - e_quote
    jmp die

bad_quote_cfg:
    lea rsi, [e_quote_cfg]
    mov rdx, e_quote_cfg_e - e_quote_cfg
    jmp die

bad_flag:
    lea rsi, [e_flag]
    mov rdx, e_flag_e - e_flag
    jmp die

bad_case:
    lea rsi, [e_case]
    mov rdx, e_case_e - e_case
    jmp die

bad_hid_comb:
    lea rsi, [e_hid]
    mov rdx, e_hid_e - e_hid
    jmp die

bad_ig_comb:
    lea rsi, [e_ig]
    mov rdx, e_ig_e - e_ig
    jmp die

bad_abs_comb:
    lea rsi, [e_abs]
    mov rdx, e_abs_e - e_abs
    jmp die

bad_cfg_missing:
    lea rsi, [e_cfg_missing]
    mov rdx, e_cfg_missing_e - e_cfg_missing
    jmp die

bad_cfg_comb:
    lea rsi, [e_cfg_comb]
    mov rdx, e_cfg_comb_e - e_cfg_comb
    jmp die

bad_cfg_read:
    lea rsi, [e_cfg_read]
    mov rdx, e_cfg_read_e - e_cfg_read
    jmp die

bad_cfg_big:
    lea rsi, [e_cfg_big]
    mov rdx, e_cfg_big_e - e_cfg_big
    jmp die

bad_cfg_nul:
    lea rsi, [e_cfg_nul]
    mov rdx, e_cfg_nul_e - e_cfg_nul
    jmp die

bad_cfg_notopt:
    lea rsi, [e_cfg_notopt]
    mov rdx, e_cfg_notopt_e - e_cfg_notopt
    jmp die

bad_cfg_cli:
    lea rsi, [e_cfg_cli]
    mov rdx, e_cfg_cli_e - e_cfg_cli
    jmp die

bad_cfg_quote:
    lea rsi, [e_cfg_quote]
    mov rdx, e_cfg_quote_e - e_cfg_quote
    jmp die

bad_cfg_path:
    lea rsi, [e_cfg_path]
    mov rdx, e_cfg_path_e - e_cfg_path
    jmp die

big:
    lea rsi, [e_big]
    mov rdx, e_big_e - e_big
    jmp die

scratch_full:
    lea rsi, [e_scratch]
    mov rdx, e_scratch_e - e_scratch
    jmp die

bad_name_len:
    lea rsi, [e_name_len]
    mov rdx, e_name_len_e - e_name_len
    jmp die


; globmatch: rdi = pattern, rsi = string (both NUL-terminated) -> al = 1 on a
; whole-string match. gitignore syntax: '*' stops at '/', "**/" spans any
; number of path components, "/**" at the end spans everything below.
; --case (smart, sensitive, insensitive) applies only to the search pattern;
; .gitignore pattern matching is always exact (case-sensitive).
    global globmatch:function (globmatch.end_func - globmatch)
globmatch:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rdi                     ; pattern start
    mov r13, rsi
.loop:
    mov al, [rbx]
    test al, al
    jz .end
    cmp al, '*'
    je .star
    cmp al, '?'
    je .qmark
    cmp al, [r13]
    jne .fail
    inc rbx
    inc r13
    jmp .loop
.end:
    cmp byte [r13], 0
    sete al
    jmp .ret
.qmark:
    mov al, [r13]
    test al, al
    jz .fail
    cmp al, '/'
    je .fail
    inc rbx
    inc r13
    jmp .loop
.star:
    mov r14, rbx                     ; first star of the run
    xor ecx, ecx
.scan_star:
    inc rbx
    cmp byte [rbx], '*'
    jne .stars_done
    mov ecx, 1
    jmp .scan_star
.stars_done:
    test ecx, ecx
    jz .plain
    cmp byte [rbx], '/'
    je .starstar_slash
    cmp byte [rbx], 0
    jne .plain                       ; "**x": git reads it as a plain '*'
    cmp r14, r12
    je .plain
    cmp byte [r14-1], '/'
    jne .plain
    mov eax, 1                       ; trailing "/**": everything below
    jmp .ret
.starstar_slash:                     ; "**/" = zero or more components
.ssl:
    lea rdi, [rbx+1]
    mov rsi, r13
    call globmatch
    test al, al
    jnz .succ
.ssl_skip:
    mov al, [r13]
    test al, al
    jz .fail
    inc r13
    cmp al, '/'
    jne .ssl_skip
    jmp .ssl
.plain:                              ; single '*', does not cross '/'
.ps:
    mov rdi, rbx
    mov rsi, r13
    call globmatch
    test al, al
    jnz .succ
    mov al, [r13]
    test al, al
    jz .fail
    cmp al, '/'
    je .fail
    inc r13
    jmp .ps
.succ:
    mov eax, 1
    jmp .ret
.fail:
    xor eax, eax
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
globmatch.end_func:

; ig_ignored: rdi = entry name, rsi = entry path, rdx = is dir -> al
; ig_chain links one immutable node per directory that has rules, innermost
; last. Ancestors are applied before the node itself, so the deepest matching
; rule still wins - the order the single-threaded walk appended them in.
; ig_ignored_bounded also takes rcx = the path length being tested; rules from
; directories at or below it do not govern it, so the root check can test an
; ancestor without applying rules that belong to that ancestor's children.
; Both set r10 = the longest rule prefix that may match and tail-call ig_apply.
    global ig_ignored:function (ig_ignored.end_func - ig_ignored)
ig_ignored:
    mov r10, -1                      ; every rule governs this path
    jmp ig_apply
ig_ignored.end_func:

    global ig_ignored_bounded:function (ig_ignored_bounded.end_func - ig_ignored_bounded)
ig_ignored_bounded:
    mov r10, rcx                     ; rules with a longer prefix are skipped
    jmp ig_apply
ig_ignored_bounded.end_func:

    global ig_apply:function (ig_apply.end_func - ig_apply)
ig_apply:
    push rbx
    push rbp
    push r12
    push r13
    push r15
    mov rbx, rdi
    mov rbp, rsi
    mov r13, rdx
    xor r12d, r12d                   ; result so far
    mov r15, [r14+ig_chain]
    call ig_levels
    mov eax, r12d
    pop r15
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
ig_apply.end_func:

; ig_levels: apply r15's rules, then its ancestors'
    global ig_levels:function (ig_levels.end_func - ig_levels)
ig_levels:
    mov rax, [r15+NODE_PARENT]
    test rax, rax
    jz .self
    push r15                         ; our own node, back after the recursion
    mov r15, rax                     ; ancestors first: the deepest match wins
    call ig_levels
    pop r15
.self:
    mov r8, [r15+NODE_RULES]
    mov rcx, [r15+NODE_NRULES]
    xor r9d, r9d
.rule:
    cmp r9, rcx
    jae .ret
    mov rax, r9
    shl rax, 5
    add rax, r8
    cmp qword [rax+16], r10          ; a rule governs only paths below its dir
    ja .skip
    push rax
    mov rdx, [rax+8]                 ; flags
    test rdx, F_DIR
    jz .ok
    test r13, r13
    jnz .ok
    pop rax                          ; a dir rule cannot match a non-directory
    jmp .skip
.ok:
    mov rdi, [rax]
    test rdx, F_ANCHOR
    jz .unanchored
    mov rdx, [rax+16]                ; rule's directory prefix length
    lea rsi, [rbp+rdx]               ; match the path below that directory
    jmp .match
.unanchored:
    mov rsi, rbx                     ; match the entry's name
.match:
    call globmatch
    pop rdx                          ; the rule record; al stays the result
    mov rcx, [r15+NODE_NRULES]        ; globmatch reuses rcx
    test al, al
    jz .skip
    mov rdx, [rdx+8]
    test rdx, F_NEG
    jnz .unignore
    mov r12d, 1
    jmp .skip
.unignore:
    xor r12d, r12d
.skip:
    inc r9
    jmp .rule
.ret:
    ret
ig_levels.end_func:

; ig_add_line: rdi = one .gitignore line, NUL-terminated; appends a rule to
; this thread's scratch array. [r14+ig_prefix] (the containing directory's
; length plus one, or zero at the repository root) is the rule's prefix.
    global ig_add_line:function (ig_add_line.end_func - ig_add_line)
ig_add_line:
    mov al, [rdi]
    test al, al
    jz .ret                          ; blank line
    cmp al, '#'
    je .ret
    mov rsi, rdi
.find_end:
    cmp byte [rsi], 0
    je .trim
    inc rsi
    jmp .find_end
.trim:
    cmp rsi, rdi
    je .ret                          ; whitespace only
    mov al, [rsi-1]
    cmp al, ' '
    je .trim_one
    cmp al, 9
    jne .trimmed
.trim_one:
    dec rsi
    jmp .trim
.trimmed:
    mov byte [rsi], 0
    xor r11d, r11d                   ; flags
    cmp byte [rdi], '!'
    jne .no_neg
    or r11d, F_NEG
    inc rdi
    cmp rdi, rsi
    jae .ret                         ; a lone "!"
.no_neg:
    cmp byte [rsi-1], '/'
    jne .no_dir
    or r11d, F_DIR
    dec rsi
    mov byte [rsi], 0
    cmp rdi, rsi
    jae .ret
.no_dir:
    cmp byte [rdi], '/'
    jne .scan_slash
    or r11d, F_ANCHOR
    inc rdi
.scan_slash:                         ; any other '/' anchors it too
    mov rcx, rdi
.sl:
    cmp rcx, rsi
    jae .store
    cmp byte [rcx], '/'
    je .anchored
    inc rcx
    jmp .sl
.anchored:
    or r11d, F_ANCHOR
.store:
    cmp rdi, rsi
    jae .ret
    mov rax, [r14+ig_nrules]
    cmp rax, IG_MAX
    jae .too_many                    ; rule table full: fatal
    ; copy the pattern out of igbuf, which this thread reuses for the next
    ; directory; rules handed to another thread (as a chain node) outlive it,
    ; hence ig_alloc
    push r12
    mov r12, rdi                     ; pattern start
    mov rcx, rsi
    sub rcx, rdi
    inc rcx                          ; length, NUL included
    push rcx
    mov rdi, rcx
    call ig_alloc
    pop rcx
    mov r10, rax                     ; the copy
    mov rdi, rax
    mov rsi, r12
    rep movsb
    pop r12
    mov rdi, r10
    mov rax, [r14+ig_nrules]
    mov rcx, rax
    shl rcx, 5
    lea rdx, [r14+ig_rules]
    add rdx, rcx
    mov [rdx], rdi
    mov [rdx+8], r11                 ; flags
    mov rcx, [r14+ig_prefix]         ; 0 at a repository root; else len+1
    mov [rdx+16], rcx
    inc qword [r14+ig_nrules]
.ret:
    ret
.too_many:
    lea rsi, [e_ig_many]
    mov rdx, e_ig_many_e - e_ig_many
    jmp ignore_limit_error
ig_add_line.end_func:

; join_path: rdi = destination, rsi = base, rdx = base length, rcx =
; NUL-terminated suffix. Copies base, inserts '/' only when the base is
; non-empty and does not already end in '/', then copies the suffix and its
; NUL. Returns rax = total length. Clobbers rsi, rdi, rcx, rdx, r8-r10.
    global join_path:function (join_path.end_func - join_path)
join_path:
    mov r10, rcx                     ; the suffix
    mov r9, rdx                      ; running length
    mov rcx, rdx
    rep movsb
    test r9, r9
    jz .nosep
    cmp byte [rdi-1], '/'
    je .nosep
    mov byte [rdi], '/'
    inc rdi
    inc r9
.nosep:
    mov rcx, r10
.copy:
    mov al, [rcx]
    mov [rdi], al
    inc rcx
    inc rdi
    inc r9
    test al, al
    jnz .copy
    mov rax, r9
    dec rax                          ; length without the NUL
    ret
join_path.end_func:

; load_ignore: read a directory's .gitignore into igbuf and append its rules.
; rdi = directory path, rsi = its length, rdx = rule prefix length (0 at a
; repository root, otherwise the ignore match path length + 1).
; If it added any, publish a chain node holding a copy of the whole active
; rule stack, so child groups created below it keep their ancestors' rules.
    global load_ignore:function (load_ignore.end_func - load_ignore)
load_ignore:
    push rbx
    push r12
    push r13
    sub rsp, 32
    cmp qword [git_repo], 0
    je .ret
    mov [rsp], rdi                   ; directory path
    mov [rsp+8], rsi                 ; its length
    mov [rsp+16], rdx                ; rule prefix length
    mov rbx, [r14+ig_nrules]
    mov [rsp+24], rbx                ; rules before this file
    lea rdi, [r14+TSTATE.ig_path]
    mov rsi, [rsp]
    mov rdx, [rsp+8]
    lea rcx, [igname]
    call join_path
    cmp rax, PATH_MAX + 15
    ja .ret                          ; cannot even name it: leave rules off
    mov rax, SYS_openat
    mov rdi, AT_FDCWD
    lea rsi, [r14+TSTATE.ig_path]
    xor edx, edx
    xor r10d, r10d
    syscall
    test rax, rax
    js .ret
    mov r8, rax                      ; fd
    lea rsi, [r14+igbuf]
    xor r10d, r10d                   ; bytes read
.read:
    mov rax, SYS_read
    mov rdi, r8
    mov rdx, IGBUF_SZ - 1
    sub rdx, r10
    syscall
    test rax, rax
    js .read_error
    jz .read_done                    ; EOF
    add r10, rax
    add rsi, rax
    cmp r10, IGBUF_SZ - 1
    jb .read
.probe:
    mov rax, SYS_read
    mov rdi, r8
    lea rsi, [r14+TSTATE.igbuf + IGBUF_SZ - 1]
    mov edx, 1
    syscall
    test rax, rax
    js .probe_error
    jnz .too_large
    jmp .read_done                   ; EOF exactly at the cap
.probe_error:
    cmp rax, -4                      ; -EINTR: retry the probe
    je .probe
    mov rax, SYS_close
    mov rdi, r8
    syscall
    jmp .ret                         ; ignore this unreadable .gitignore
.too_large:
    mov rax, SYS_close
    mov rdi, r8
    syscall
    lea rsi, [e_ig_big]
    mov rdx, e_ig_big_e - e_ig_big
    jmp ignore_limit_error
.read_error:
    cmp rax, -4                      ; -EINTR: retry the same read
    je .read
    mov rax, SYS_close               ; close; do not parse partial contents
    mov rdi, r8
    syscall
    jmp .ret                         ; ignore this unreadable .gitignore
.read_done:
    mov rax, SYS_close
    mov rdi, r8
    syscall
    test r10, r10
    jz .ret
    mov rax, [rsp+16]
    mov [r14+ig_prefix], rax
    lea r8, [r14+igbuf]
    lea r9, [r8+r10]                 ; end of content
.line:
    cmp r8, r9
    jae .publish
    mov rsi, r8
.nl:
    cmp rsi, r9
    jae .eof
    cmp byte [rsi], 10
    je .found
    inc rsi
    jmp .nl
.found:
    mov byte [rsi], 0
    inc rsi
    mov rdi, r8
    mov r8, rsi
    call ig_add_line
    jmp .line
.eof:
    mov byte [r9], 0                 ; buffer keeps a byte for this NUL
    mov rdi, r8
    call ig_add_line
    jmp .publish                     ; that was the last line: r8 cannot advance
.publish:
    mov rax, [r14+ig_nrules]
    cmp rax, [rsp+24]
    je .ret                          ; no new rules: the chain is unchanged
    mov rdi, NODE_SZ
    call ig_alloc
    mov rbx, rax                     ; the node
    mov rcx, [r14+ig_nrules]
    sub rcx, [rsp+24]                ; only this directory's own rules
    mov [rbx+NODE_NRULES], rcx
    mov rcx, [r14+ig_chain]
    mov [rbx+NODE_PARENT], rcx
    mov [r14+ig_chain], rbx
    mov rcx, [r14+ig_nrules]
    sub rcx, [rsp+24]
    shl rcx, 5
    push rcx
    mov rdi, rcx
    call ig_alloc
    pop rcx
    mov [rbx+NODE_RULES], rax
    mov rdi, rax
    lea rsi, [r14+ig_rules]
    mov rdx, [rsp+24]
    shl rdx, 5
    add rsi, rdx                     ; this level's first rule
    rep movsb
    mov rax, [rsp+24]                ; rules are copied into the node: free the
    mov [r14+ig_nrules], rax         ; scratch slots, so IG_MAX is per directory
.ret:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret
load_ignore.end_func:

; arena_put: append the record [d_type][matched][name,0], followed by tail
; padding, using packed metadata in rdi.
; rdi = d_type | (matched << 8), r15 = d_name -> rax = record, rdx = sort key
; (first 8 name bytes, big-endian, zero after the NUL).
; The padding is 16 bytes, so the 8-byte key read at +2 and tie_cmp's 16-byte
; windows stay inside the record for every name length: with only the two
; metadata bytes, the name and its NUL, salloc's rounding to 8 leaves a name of
; 1 to 5 bytes in an 8-byte block, and the key read takes 2 bytes of the next
; record. tie_cmp reads at most 15 bytes past the NUL, which the padding covers.
; The length pass could be avoided by allocating d_reclen, but that wastes
; ~27 bytes per entry (~80 MB on /nix/store), so the length comes from strlen.
; in: r9 = this entry's d_reclen (loaded by walk_dir at the getdents64 batch);
; the length must fit it, so r9 has to stay live across the strlen call, and it
; is: strlen keeps r8-r11 by contract. The two-instruction check costs
; about 4 instructions per entry (about +1 %), and it is in every build.
; Clobbers rax, rcx, rdx, rsi, rdi - not r8-r11/r14/r15, which the directory
; loop is holding - and, through strlen, ymm0/ymm1 and the upper ymm halves.
    global arena_put:function (arena_put.end_func - arena_put)
arena_put:
    push rbx
    push r12
    push r13
    mov rbx, r15
    mov r12, rdi                    ; packed metadata
    mov rdi, rbx
    call strlen                     ; rax = name length
    mov r13, rax
    cmp r13, r9                     ; d_reclen of this entry: the name and its
    ja bad_name_len                 ; NUL fit; a corrupt length wraps above it
    lea rdi, [r13+19]               ; record, then 16 bytes of tail padding
    call salloc
    mov [rax], r12w
    lea rdi, [rax+2]
    mov rsi, rbx
    lea rcx, [r13+1]
    rep movsb
    mov rdx, [rax+2]                ; the key, from the copy; the padding keeps
                                    ; the 8-byte read inside the record
    cmp r13, 8
    jae .whole
    mov ecx, r13d
    shl ecx, 3
    mov esi, 1
    shl rsi, cl
    dec rsi
    and rdx, rsi                    ; keep only the name's own bytes
.whole:
    bswap rdx
    pop r13
    pop r12
    pop rbx
    ret
arena_put.end_func:

; grow_table: double the current directory's pointer table into fresh scratch.
; The old copy is garbage until walk_dir's frame ends and gives all of it back.
    global grow_table:function (grow_table.end_func - grow_table)
grow_table:
    push rbx
    mov rbx, [r14+TSTATE.tab_ptr]
    mov rax, [r14+TSTATE.tab_cap]
    test rax, rax
    jz .capped
    shl rax, 1                       ; otherwise double
    jmp .store
.capped:
    mov rax, 256                     ; first grow: no table yet
.store:
    mov [r14+TSTATE.tab_cap], rax
    shl rax, 4                       ; 16-byte entries
    mov rdi, rax
    call salloc
    mov [r14+TSTATE.tab_ptr], rax
    mov rcx, [r14+TSTATE.tab_n]
    shl rcx, 4
    mov rdi, rax
    mov rsi, rbx                     ; the old array, absent on the first grow
    rep movsb
    pop rbx
    ret
grow_table.end_func:

; try_range_split: rdi = sorted {key,name} table, rsi = N.  If the directory is
; large enough, copy contiguous slices of the table and its name records into
; arena-backed range groups.  Each range owns its slice, so there is no shared
; slab and no refcount.  All ranges are pushed first, then linked in order, so
; the first range can be claimed by the owner while workers take the rest.
; Returns eax=1 after publishing the groups.
    global try_range_split:function (try_range_split.end_func - try_range_split)
try_range_split:
    push rbx
    push rbp
    push r12
    push r13
    push r15
    sub rsp, 128
    mov [rsp+0], rdi                 ; source table
    mov [rsp+8], rsi                 ; N
    mov rax, rsi
    add rax, CHUNK_MIN - 1
    xor edx, edx
    mov rcx, CHUNK_MIN
    div rcx
    cmp rax, MAX_RANGE_CHUNKS
    jbe .k_ok
    mov eax, MAX_RANGE_CHUNKS
.k_ok:
    cmp rax, 2
    jb .no
    mov [rsp+16], rax                ; K
    mov rdi, rax
    shl rdi, 3
    call salloc
    mov [rsp+96], rax                ; group pointer array
    xor r12d, r12d                   ; range index
.range_loop:
    cmp r12, [rsp+16]
    jae .yes
    mov rax, r12
    imul rax, [rsp+8]
    xor edx, edx
    div qword [rsp+16]
    mov [rsp+24], rax                ; lo
    lea rax, [r12+1]
    imul rax, [rsp+8]
    xor edx, edx
    div qword [rsp+16]
    mov [rsp+32], rax                ; hi
    sub rax, [rsp+24]
    mov [rsp+40], rax                ; count

    ; measure and copy this slice's names (metadata + NUL included)
    xor r13d, r13d
    mov rbx, [rsp+24]
.name_scan:
    cmp rbx, [rsp+32]
    jae .name_scanned
    mov rax, rbx
    shl rax, 4
    add rax, [rsp+0]
    mov rdi, [rax+8]
    call strlen
    add rax, 3
    add r13, rax
    inc rbx
    jmp .name_scan
.name_scanned:
    mov [rsp+48], r13                ; name bytes
    mov rdi, GRP_SZ
    call alloc
    mov [rsp+56], rax                ; group
    mov rdi, [rsp+40]
    shl rdi, 4
    call alloc
    mov [rsp+64], rax                ; table copy
    mov rdi, [rsp+48]
    call alloc
    mov [rsp+72], rax                ; names copy
    mov rax, [r14+path_len]
    mov [rsp+80], rax
    lea rdi, [rax+1]
    call alloc
    mov [rsp+88], rax                ; path copy
    mov rcx, [rsp+80]
    lea rsi, [r14+path_buf]
    mov rdi, rax
    rep movsb
    mov byte [rdi], 0
    mov rax, [r14+ign_len]
    mov [rsp+104], rax               ; ignore match path length
    lea rdi, [rax+1]
    call alloc
    mov [rsp+112], rax               ; ignore match path copy
    mov rcx, [rsp+104]
    lea rsi, [r14+ign_buf]
    mov rdi, rax
    rep movsb
    mov byte [rdi], 0

    mov rbx, [rsp+24]                ; source index
    mov r13, [rsp+72]                ; names cursor
    mov rbp, [rsp+64]                ; table cursor
.copy_loop:
    cmp rbx, [rsp+32]
    jae .copy_done
    mov rax, rbx
    shl rax, 4
    add rax, [rsp+0]
    mov rdi, [rax+8]                 ; source name
    call strlen
    mov r15, rax
    add r15, 3                       ; metadata + name + NUL
    mov rax, rbx
    shl rax, 4
    add rax, [rsp+0]
    mov rsi, [rax+8]
    sub rsi, 2
    mov rdi, r13
    mov rcx, r15
    rep movsb
    lea rax, [r13+2]                 ; new name record
    mov [rbp+0], rax
    mov [rbp+8], rax
    add r13, r15
    add rbp, 16
    inc rbx
    jmp .copy_loop
.copy_done:
    mov rbx, [rsp+56]
    mov qword [rbx+GRP_WORK_NEXT], 0
    mov qword [rbx+GRP_ITEM_NEXT], 0
    mov dword [rbx+GRP_STATE], GRP_NEW
    mov dword [rbx+GRP_KIND], GRP_RANGE
    mov qword [rbx+GRP_FIRST], 0
    mov qword [rbx+GRP_LAST], 0
    mov rax, [rsp+88]
    mov [rbx+GRP_PATH], rax
    mov rax, [rsp+80]
    mov [rbx+GRP_PATHLEN], rax
    mov rax, [rsp+112]
    mov [rbx+GRP_IGNPATH], rax
    mov rax, [rsp+104]
    mov [rbx+GRP_IGNLEN], rax
    mov rax, [r14+ig_chain]
    mov [rbx+GRP_CHAIN], rax
    mov rax, [r14+f_deep]
    mov [rbx+GRP_DEPTH], rax
    mov rax, [rsp+64]
    mov [rbx+GRP_TAB], rax
    mov rax, [rsp+72]
    mov [rbx+GRP_NAMES], rax
    mov rax, [rsp+40]
    mov [rbx+GRP_N], rax
    mov rdi, rbx
    call push_group
    mov rcx, [rsp+96]
    mov [rcx+r12*8], rbx
    inc r12
    jmp .range_loop
.yes:
    ; Every range is already on the work stack.  Publish them in output order;
    ; link_group claims the first one itself if no worker beat it.
    xor r12d, r12d
.publish:
    cmp r12, [rsp+16]
    jae .published
    mov rcx, [rsp+96]
    mov rdi, [rcx+r12*8]
    call link_group
    inc r12
    jmp .publish
.published:
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    add rsp, 128
    pop r15
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
try_range_split.end_func:

; type_ok: does the entry of resolved d_type edi survive the type filters?
; Called only when type_filter is set.  Inclusion (--type, when given) and
; exclusion (--exclude-type, when given) use the same predicate, so a category
; matches exactly the same entries whichever option names it.  A real regular
; file matches TYPE_F and a real directory matches TYPE_D; a symlink matches
; neither, whatever its target.  TYPE_L matches every symlink.  TYPE_B matches
; only symlinks whose target definitively does not exist (ENOENT, ENOTDIR,
; ELOOP, ENAMETOOLONG), so broken is a subset of l; any other resolution
; failure is indeterminate ("when in doubt, not broken").  Inclusion is the
; union of its values and exclusion is the union it subtracts, so type_ok
; returns 1 when inclusion selects the entry and exclusion does not.  The
; lookup follows the chain but never makes the walk descend.  path_buf must
; hold the entry's full path.
    global type_ok:function (type_ok.end_func - type_ok)
type_ok:
    cmp byte [type_seen], 0
    je .excl
    lea rsi, [res_type]
    call .match
    test al, al
    jz .no
.excl:
    cmp byte [excl_seen], 0
    je .yes
    lea rsi, [res_excl]
    call .match
    test al, al
    jnz .no
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret
.match:                              ; rsi = category mask; edi is preserved
    mov r9, rsi                      ; mask; syscall preserves r9
    movzx ecx, dil
    cmp ecx, DT_LNK
    jne .plain
    test qword [r9], TYPE_L
    jnz .yes                         ; every symlink; the target is not consulted
    test qword [r9], TYPE_B
    jz .no                           ; f and d never match a symlink
    push rdi                         ; syscall needs rdi, but .match is called
    mov rax, SYS_newfstatat          ;   twice and edi is the entry's d_type
    mov rdi, AT_FDCWD
    lea rsi, [r14+path_buf]
    lea rdx, [r14+statbuf]
    xor r10d, r10d                   ; no AT_SYMLINK_NOFOLLOW
    syscall
    pop rdi
    test rax, rax
    jns .no                          ; the target resolves: not broken
    ; stat returns -errno.  Only definitive absence counts; EACCES, EIO,
    ; ESTALE and friends are indeterminate ("when in doubt, not broken").
    neg eax
    cmp eax, 2                       ; ENOENT
    je .yes
    cmp eax, 20                      ; ENOTDIR
    je .yes
    cmp eax, 40                      ; ELOOP
    je .yes
    cmp eax, 36                      ; ENAMETOOLONG
    je .yes
    jmp .no
.plain:
    bt qword [r9], rcx
    setc al
    ret
type_ok.end_func:

; resolve_type: read the type of the entry whose full path is in path_buf,
; without following links.  The caller's mkpath has already built the path.
; Returns eax = DT_DIR, DT_REG or DT_LNK; any other type, and a failed lstat,
; returns 0 (DT_UNKNOWN) and discards the error.  Never changes path_buf.
    global resolve_type:function (resolve_type.end_func - resolve_type)
resolve_type:
    mov rax, SYS_newfstatat
    mov rdi, AT_FDCWD
    lea rsi, [r14+path_buf]
    lea rdx, [r14+statbuf]
    mov r10, 0x100                   ; AT_SYMLINK_NOFOLLOW
    syscall
    test rax, rax
    js .other
    mov eax, [r14+statbuf+24]        ; st_mode
    and eax, 0xF000
    cmp eax, 0x4000                  ; S_IFDIR
    je .dir
    cmp eax, 0x8000                  ; S_IFREG
    je .reg
    cmp eax, 0xA000                  ; S_IFLNK
    je .lnk
.other:
    xor eax, eax
    ret
.dir:
    mov eax, DT_DIR
    ret
.reg:
    mov eax, DT_REG
    ret
.lnk:
    mov eax, DT_LNK
    ret
resolve_type.end_func:

; entry_pipeline: run one entry through the ignore rules, the cached or
; pattern name match, the type filter and print_entry.  r12 = name record,
; edi = resolved d_type, r13 = is-dir flag, rbx = base path length and rbp =
; path length (current only when the path has been built).  mkpath runs only
; when a check or the print needs the path: before ig_ignored when the ignore
; chain is non-empty, before type_ok for a link, and before print_entry.  A
; directory's path must already be current, because the caller descends with
; rbp.  On return r13 is 0 when the entry was ignored or its path overflowed,
; so the caller skips it; otherwise r13 is still the is-dir flag, and a
; nonzero value means the caller may descend.  Preserves rbx, r12, r14 and
; r15; rbp is left holding mkpath's entry length (-1 on overflow).
    global entry_pipeline:function (entry_pipeline.end_func - entry_pipeline)
entry_pipeline:
    push rdi                         ; resolved type; calls below eat edi
    ; A non-directory that fails the pattern is settled before the ignore
    ; rules, as the parse prefilter settles known files: an ignored file that
    ; cannot match is counted under pattern, not gitignore (and no ignore
    ; path is built for it). --stats only; the result set is unchanged.
    test r13b, r13b
    jnz .ignore_chain
    test byte [r12-1], 1             ; parse-time cached name match
    jnz .ignore_chain
    mov rdx, [pat_len]
    test rdx, rdx
    jz .ignore_chain
    mov rdi, r12
    mov rsi, [pat_ptr]
    call name_match
    test al, al
    jz .pat_skip
    or byte [r12-1], 1               ; remember it: .check_match would repeat it
.ignore_chain:
    mov rax, [r14+ig_chain]
    test rax, rax
    jz .check_match
    call walk_dir.mkpath             ; ig_ignored() wants the match path
    test rbp, rbp
    js .skip
    mov rdi, r12
    lea rsi, [r14+ign_buf]
    mov rdx, r13
    call ig_ignored
    test al, al
    jz .check_match
    inc qword [r14+TSTATE.st_ig]
    jmp .skip
.check_match:
    test byte [r12-1], 1             ; parse-time cached name match
    jnz .name_ok
    mov rdx, [pat_len]
    test rdx, rdx
    jz .name_ok                      ; no pattern still needs the type gate
    mov rdi, r12
    mov rsi, [pat_ptr]
    call name_match                  ; directories and unknown types only
    test al, al
    jz .pat_proceed
.name_ok:
    cmp byte [type_filter], 0
    je .matched
    cmp byte [rsp], DT_LNK
    jne .gate_call
    call walk_dir.mkpath             ; type_ok follows the link via path_buf
    test rbp, rbp
    js .skip
.gate_call:
    mov edi, [rsp]
    call type_ok
    test al, al
    jz .type_proceed
.matched:
    call walk_dir.mkpath             ; print_entry() wants the path
    test rbp, rbp
    js .skip
    mov rdi, rbp
    movzx esi, byte [rsp]            ; the resolved d_type pushed at entry
    call print_entry
.proceed:
    add rsp, 8
    ret
.pat_proceed:                        ; --stats: matched nothing, but may still walk
    inc qword [r14+TSTATE.st_pat]
    jmp .proceed
.pat_skip:                           ; --stats: a non-directory cannot walk
    inc qword [r14+TSTATE.st_pat]
    jmp .skip
.type_proceed:
    inc qword [r14+TSTATE.st_type]
    jmp .proceed
.skip:
    xor r13d, r13d                   ; the caller's descent test skips it
    add rsp, 8
    ret
entry_pipeline.end_func:

; walk_wide: rdi = sorted table, rsi = N.  Prepass resolves types and filters,
; creating and pushing a group for every non-ignored directory before any of
; them is linked.  Publish then walks the table in order, prints the matching
; lines and links each child; a child still NEW is claimed and executed inline.
; Because every sibling is already on the work stack, that inline execution
; cannot serialise the level and cannot deadlock the writer.
    global walk_wide:function (walk_wide.end_func - walk_wide)
walk_wide:
    push rbx
    push rbp
    push r12
    push r13
    push r15
    sub rsp, 96
    mov [rsp+0], rdi                 ; table
    mov [rsp+8], rsi                 ; N
    mov rax, [r14+TSTATE.sc_top]
    mov [rsp+16], rax                ; scratch mark
    mov rdi, rsi
    call salloc
    mov [rsp+24], rax                ; flags
    mov rdi, rax
    xor eax, eax
    mov rcx, [rsp+8]
    rep stosb
    mov rdi, [rsp+8]
    shl rdi, 3
    call salloc
    mov [rsp+32], rax                ; child groups
    mov rdi, rax
    xor eax, eax
    mov rcx, [rsp+8]
    shl rcx, 3
    rep stosb
    mov rbx, [r14+path_len]
    xor r15d, r15d
.prepass:
    cmp r15, [rsp+8]
    jae .publish
    mov rax, r15
    shl rax, 4
    add rax, [rsp+0]
    mov r12, [rax+8]
    movzx r13d, byte [r12-2]
    mov [rsp+40], r13
    mov qword [rsp+48], 0            ; path not built for this entry yet
    test r13b, r13b
    jnz .have_type
    call walk_dir.mkpath             ; DT_UNKNOWN needs a path for lstat
    test rbp, rbp
    js .ignored
    mov qword [rsp+48], 1
    call resolve_type                ; DT_UNKNOWN: lstat without following
    mov byte [r12-2], al             ; write the resolved type back
.have_type:
    movzx r13d, byte [r12-2]
    mov [rsp+40], r13
    ; A non-directory that fails the pattern is settled before the ignore
    ; rules, as the parse prefilter settles known files.
    cmp r13b, DT_DIR
    je .ignore_chain
    test byte [r12-1], 1
    jnz .ignore_chain
    mov rdx, [pat_len]
    test rdx, rdx
    jz .ignore_chain
    mov rdi, r12
    mov rsi, [pat_ptr]
    call name_match
    test al, al
    jz .pat_early
    or byte [r12-1], 1
.ignore_chain:
    mov rax, [r14+ig_chain]
    test rax, rax
    jz .no_ignore
    cmp qword [rsp+48], 0
    jne .ignore_path_ready
    call walk_dir.mkpath             ; ignore rules may need the full path
    test rbp, rbp
    js .ignored
    mov qword [rsp+48], 1
.ignore_path_ready:
    mov rdi, r12
    lea rsi, [r14+ign_buf]
    xor edx, edx
    cmp r13b, DT_DIR
    sete dl
    call ig_ignored
    test al, al
    jz .no_ignore
    inc qword [r14+TSTATE.st_ig]     ; --stats: only the rule branch counts here
    jmp .ignored
.no_ignore:
    xor r13d, r13d                   ; match flag
    test byte [r12-1], 1
    jnz .type_gate                   ; cached name match; the type is decided here
    mov rdx, [pat_len]
    test rdx, rdx
    jz .type_gate
    mov rdi, r12
    mov rsi, [pat_ptr]
    call name_match
    test al, al
    jz .pat_reject
.type_gate:
    cmp byte [type_filter], 0
    je .matched
    movzx edi, byte [rsp+40]
    cmp edi, DT_LNK
    jne .gate_call
    cmp qword [rsp+48], 0
    jne .gate_call
    call walk_dir.mkpath             ; type_ok follows the link via path_buf
    test rbp, rbp
    js .ignored
    mov qword [rsp+48], 1
.gate_call:
    movzx edi, byte [rsp+40]
    call type_ok
    test al, al
    jz .type_reject
.matched:
    mov r13d, 2
    jmp .match_done
.pat_early:                          ; --stats: a non-directory cannot walk
    inc qword [r14+TSTATE.st_pat]
    xor r13d, r13d
    jmp .match_done
.pat_reject:                         ; --stats: flag 0 still walks a directory
    inc qword [r14+TSTATE.st_pat]
    jmp .match_done
.type_reject:
    inc qword [r14+TSTATE.st_type]
.match_done:
    mov rax, [rsp+24]
    mov [rax+r15], r13b
    cmp byte [rsp+40], 4
    jne .prep_next
    mov rax, [depth_max]
    cmp qword [r14+f_deep], rax
    jae .prep_next                   ; at the upper bound: print only, never open
    cmp qword [rsp+48], 0
    jne .dir_path_ready
    call walk_dir.mkpath             ; groups need their complete directory path
    test rbp, rbp
    js .ignored
    mov qword [rsp+48], 1
.dir_path_ready:
    mov rdi, rbp
    call make_group
    mov rcx, [rsp+32]
    mov [rcx+r15*8], rax
    jmp .prep_next
.ignored:
    mov rax, [rsp+24]
    mov byte [rax+r15], 1
.prep_next:
    inc r15
    jmp .prepass
.publish:
    xor r15d, r15d
.pub_loop:
    cmp r15, [rsp+8]
    jae .wide_done
    mov rax, [rsp+24]
    movzx ecx, byte [rax+r15]
    test cl, 1
    jnz .pub_next
    test cl, 2
    jz .pub_link
    mov rax, r15
    shl rax, 4
    add rax, [rsp+0]
    mov r12, [rax+8]
    call walk_dir.mkpath
    test rbp, rbp
    js .pub_next
    ; the prepass wrote the resolved type back into the record; walk_dir and
    ; walk_range instead pass their stack copy straight to entry_pipeline
    mov rdi, rbp
    movzx esi, byte [r12-2]          ; the resolved d_type
    call print_entry
.pub_link:
    mov rax, [rsp+32]
    mov rdi, [rax+r15*8]
    test rdi, rdi
    jz .pub_next
    call link_group
.pub_next:
    inc r15
    jmp .pub_loop
.wide_done:
    mov rax, [rsp+16]
    mov [r14+TSTATE.sc_top], rax
    add rsp, 96
    pop r15
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
walk_wide.end_func:

; walk_dir: search the directory at path_buf[0..path_len) (empty = cwd).
; Entries are collected first, sorted by name, then printed and recursed in
; that order. Collecting applies pattern and type prefilters: directories and
; unknown entries stay for traversal/fallback; known non-directories that cannot
; print are dropped, so with a selective pattern the
; sort and the scratch hold a handful of entries instead of the whole
; directory. Sorting is never skipped, whatever the directory size.
; Everything the frame allocates in scratch (names, table, and rules) is
; released when it returns: [rsp+48] holds the mark.
    global walk_dir:function (walk_dir.end_func - walk_dir)
walk_dir:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96
    ; [rsp]=saved ig_nrules [rsp+8]=saved chain [rsp+16]=count
    ; [rsp+24]=sort table [rsp+32]=split [rsp+40]=dir fd (-1: none/closed)
    ; [rsp+48]=scratch mark
    ; [rsp+56]=while parsing: this directory lists a .gitignore (as git_repo:
    ;          so 0 unless --gitignore was given and a repository was found); while iterating:
    ;          the current entry's resolved type
    ; [rsp+64]=this directory's ignore match path length
    ; [rsp+72]=1 when the selected-root descriptor was consumed below
    mov rax, [r14+ig_nrules]
    mov [rsp], rax
    mov rax, [r14+ig_chain]
    mov [rsp+8], rax
    mov qword [rsp+16], 0
    mov qword [rsp+24], 0
    mov qword [rsp+32], 0
    mov qword [r14+TSTATE.tab_n], 0
    ; a nested walk_dir is still iterating its own table: each frame starts a
    ; fresh one, in scratch above everything the frames below it hold
    mov qword [r14+TSTATE.tab_ptr], 0
    mov qword [r14+TSTATE.tab_cap], 0
    mov rax, [r14+TSTATE.sc_top]
    mov [rsp+48], rax                ; everything this frame allocates dies at .fin
    mov qword [rsp+56], 0            ; no .gitignore seen yet
    mov qword [rsp+40], -1           ; no directory open yet
    mov qword [rsp+72], 0            ; not the selected root
    mov rax, [r14+ign_len]
    mov [rsp+64], rax                ; base ignore match path length
    mov rbx, [r14+path_len]
    mov r12, [r14+f_deep]
    inc qword [r14+f_deep]
    lea rdi, [dot]
    test rbx, rbx
    jz .open
    lea rdi, [r14+path_buf]
.open:
    mov rax, [root_fd]               ; the selected root, already validated
    test rax, rax
    js .normal_open
    mov qword [root_fd], -1           ; walk_dir now owns and closes it
    mov [rsp+40], rax
    mov qword [rsp+72], 1
    jmp .opened
.normal_open:
    mov rsi, rdi                     ; the path, from the current directory
    mov rdi, [r14+TSTATE.parent_fd]
    mov qword [r14+TSTATE.parent_fd], -1
    test rdi, rdi
    js .by_path
    mov rsi, [r14+TSTATE.child_name] ; the caller left its fd and our name
    jmp .do_open
.by_path:
    mov rdi, AT_FDCWD
.do_open:
    mov rax, SYS_openat
    mov rdx, 0x10000                 ; O_DIRECTORY
    xor r10d, r10d
    syscall
    test rax, rax
    js .open_fail                    ; unreadable child: fd skips it
    mov [rsp+40], rax
.opened:
    mov rax, SYS_getdents64
    mov rdi, [rsp+40]
    lea rsi, [r14+ent_buf]
    mov rdx, ENT_BUF
    syscall
    test rax, rax
    js .read_error
    jz .collected
    lea rsi, [r14+ent_buf]
    lea r10, [rsi+rax]               ; end of this getdents batch
    LAST_BATCH
.parse:
    cmp rsi, r10
    jae .batch_end
    mov r11, rsi
    movzx eax, word [rsi+16]         ; d_reclen
    mov r9, rax
    movzx r8d, byte [rsi+18]         ; d_type
%ifdef FORCE_UNKNOWN_TYPE
    xor r8d, r8d                     ; test hook: every type unknown, so lstat
%endif
    cmp r8b, DT_LNK                  ; --stats: walker policy, not a disposition
    jne .not_link
    inc qword [r14+TSTATE.st_sym]
.not_link:
    lea r15, [rsi+19]                ; d_name
    cmp byte [r15], '.'
    jne .visible
    ; "." and ".." are path components, never entries: skipped whatever the
    ; flag is (every other name starting with . continues below, where the
    ; gate at the bottom of this branch decides walk-or-skip).
    cmp byte [r15+1], 0
    je .pskip                        ; "."
    cmp byte [r15+1], '.'
    jne .hidname                     ; any other dot-entry, incl. .gitignore
    cmp byte [r15+2], 0
    je .pskip                        ; ".."
.hidname:
    inc qword [r14+TSTATE.st_enc]    ; --stats: a dot-entry name was read
    ; A dot-entry may walk like any other (the gate below decides), but one
    ; of them matters in every mode: .gitignore. Note that the directory
    ; lists one, so load_ignore opens a file only then; without this, every
    ; directory of a repo costs a failing openat. Compared without regard to
    ; case (OR 0x20 folds letters; the '.' and the NUL are checked exactly),
    ; because open() on a case-folding filesystem would have found it under
    ; any spelling. The 8-byte load stays inside the getdents buffer. The
    ; slot is set to git_repo, so unless ignore rules are active the
    ; recorded slot stays 0 and load_ignore is never called — no branch, no
    ; code.
    ; .git itself is pruned at the gate below, name-based and gated on
    ; git_repo; the slot logic above is untouched by it.
    mov rax, [r15]
    mov rdx, 0x2020202020202020
    or rax, rdx
    mov rdx, '.gitigno'
    cmp rax, rdx
    jne .gate
    movzx eax, word [r15+8]
    or eax, 0x2020
    cmp eax, 're'
    jne .gate
    cmp byte [r15+10], 0
    jne .gate
    mov rax, [git_repo]              ; record git_repo (1 only if --gitignore AND repo):
    mov [rsp+56], rax                ;   0 suppresses load_ignore with no branch added
.gate:
    ; .git and .jj, in a repo cwd under --gitignore: pruned by name.
    ; Neither git nor jujutsu tracks anything under their metadata directories.
    ; Any d_type: directories, submodule marker files, dot-symlinks. Exact
    ; ".git" and ".jj" only — no fold, unlike the .gitignore probe above.
    ; The loads stay inside the dirent record for every name:
    ; reclen is at least 24 bytes (19 prefix + name), so 5 bytes at r15 never
    ; leave the record.
    ;   ".git" is 4 chars + NUL (dword '.git' + byte 0)
    ;   ".jj"  is 3 chars + NUL (dword '.jj\0' = 0x006a6a2e)
    cmp qword [git_repo], 0
    je .gate_hid
    cmp dword [r15], '.git'          ; 4 chars, packed little-endian
    jne .gate_jj
    cmp byte [r15+4], 0
    je .meta_skip                    ; untracked by construction: never
                                     ;   collected, never descended into
.gate_jj:
    cmp dword [r15], '.jj'           ; '.jj\0' packed little-endian (4 bytes)
    je .meta_skip
.gate_hid:
    cmp byte [hid_mode], 2
    je .hid_skip                     ; --no-hidden: hidden entries stay hidden
    jmp .visible_go                  ; a dot-entry that passed: already counted
.visible:                            ; non-dot names enter here, counted below
    inc qword [r14+TSTATE.st_enc]
.visible_go:                         ; default falls through: the dot-entry
                                     ; joins the visible path like any other
    xor edx, edx
.exclude_check:
    cmp rdx, [excl_n]
    jae .not_excluded
    mov rdi, r15
    mov rsi, [excl_names+rdx*8]
    call streq
    je .excl_skip
    inc rdx
    jmp .exclude_check
.not_excluded:
    ; Keep directories and unknown types for traversal/fallback. With a filter,
    ; discard known non-directory entries whose type bit is not selected.
    ; shortcut: known d_type may misclassify bind mounts; exact classification
    ; would require statting all entries.
    cmp r8b, DT_DIR
    je .keep
    test r8b, r8b                    ; DT_UNKNOWN
    jz .keep
    cmp byte [type_seen], 0
    je .type_visible
    bt qword [res_type], r8
    jc .type_visible
    cmp r8b, DT_LNK                  ; b keeps links for type_ok to test
    jne .type_skip
    test qword [res_type], TYPE_B
    jz .type_skip
.type_visible:
    ; Directories and unknown types were kept above; only known non-directories
    ; reach this pattern prefilter.
    mov rdx, [pat_len]
    test rdx, rdx
    jz .keep                         ; no pattern: everything matches
    mov rdi, r15
    mov rsi, [pat_ptr]
    call name_match                  ; keeps r8-r11, r15; rsi is reloaded below
    test al, al
    jz .pat_skip
    or r8d, 0x100                    ; separate cached-match metadata byte
.keep:
    mov rdi, [r14+TSTATE.tab_n]      ; room first: grow_table keeps r8-r11, r15
    cmp rdi, [r14+TSTATE.tab_cap]
    jb .room
    call grow_table
.room:
    mov rdi, r8
    call arena_put                   ; rax = record, rdx = key
    mov rdi, [r14+TSTATE.tab_n]
    shl rdi, 4
    add rdi, [r14+TSTATE.tab_ptr]
    mov [rdi], rdx                   ; the entry: key, then the name pointer;
    lea rax, [rax+2]                 ; two metadata bytes precede the name
    mov [rdi+8], rax
    inc qword [r14+TSTATE.tab_n]
    jmp .pskip
; --stats: one target per rejection reason; . and .. jump straight to .pskip
.meta_skip:
    inc qword [r14+TSTATE.st_meta]
    jmp .pskip
.hid_skip:
    inc qword [r14+TSTATE.st_hid]
    jmp .pskip
.excl_skip:
    inc qword [r14+TSTATE.st_excl]
    jmp .pskip
.type_skip:
    inc qword [r14+TSTATE.st_type]
    jmp .pskip
.pat_skip:
    inc qword [r14+TSTATE.st_pat]
.pskip:
    mov rsi, r11
    add rsi, r9
    jmp .parse
.batch_end:
    test r13d, r13d
    jnz .collected                   ; the last batch was short: no EOF call
.collect:
    mov rax, SYS_getdents64
    mov rdi, [rsp+40]
    lea rsi, [r14+ent_buf]
    mov rdx, ENT_BUF
    syscall
    test rax, rax
    js .read_error
    jz .collected
    lea r10, [rsi+rax]               ; this batch's end, not the first one's
    LAST_BATCH
    jmp .parse
.read_error:
    cmp qword [rsp+72], 0
    jne .read_die
    inc qword [r14+TSTATE.st_unread] ; child-directory errors keep the old skip
    jmp .collected
.read_die:
    neg rax
    mov edx, eax
    lea rdi, [r14+path_buf]
    mov esi, 4                       ; cannot read starting path (ERRNO)
    call die_start_path
.collected:
    cmp r12, [fd_keep]               ; r12 = this directory's depth in the walk
    jb .keep_open                    ; subdirectories will open relative to it
    mov rax, SYS_close
    mov rdi, [rsp+40]
    syscall
    mov qword [rsp+40], -1
.keep_open:
    mov rax, [r14+TSTATE.tab_n]
    mov [rsp+16], rax                ; entries collected (counted while parsing)
    mov rax, [r14+TSTATE.tab_ptr]
    mov [rsp+24], rax
    cmp qword [rsp+56], 0
    je .no_ignore                    ; no .gitignore listed: nothing to open
    lea rdi, [r14+path_buf]
    mov rsi, rbx
    mov rdx, [r14+ign_len]
    test rdx, rdx
    jz .ig_load
    inc rdx                          ; rules live one level below this directory
.ig_load:
    call load_ignore
.no_ignore:

    ; split decision: a narrow first level may split recursively; when the
    ; first level is very wide, child groups are tasks and walking inline keeps
    ; the parent-fd relative opens instead of creating one group per directory.
    cmp qword [nthreads], 1
    jbe .sorted
    cmp qword [r14+TSTATE.no_split], 0
    jne .sorted
    cmp qword [group_count], SPLIT_CAP
    jae .sorted
    mov rdx, [rsp+16]
    test rdx, rdx
    jz .sorted
    mov rsi, [rsp+24]
    xor r9d, r9d
.cnt:
    mov rax, [rsi+8]
%ifdef FORCE_WIDE_SPLIT
    inc r9                           ; test hook: FORCE_UNKNOWN_TYPE hides the
                                     ; real count, so force walk_wide anyway
%else
    cmp byte [rax-2], 4
    jne .cnt_next
    inc r9
%endif
.cnt_next:
    add rsi, 16
    dec rdx
    jnz .cnt
    cmp r9, [split_min]
    jb .sorted
    mov rax, [group_count]
    add rax, r9
    cmp rax, SPLIT_CAP
    ja .sorted                       ; too wide: walk it inline instead
    mov [root_width], r9
    mov qword [rsp+32], 1
.sorted:
    mov rax, [rsp+24]
    mov rcx, [rsp+16]
    mov r15, rax
    call sort_table
    xor r15d, r15d
    cmp qword [nthreads], 1
    jbe .no_range
    mov rax, [rsp+16]
    cmp rax, RANGE_MIN
    jb .no_range
    mov rdi, [rsp+24]
    mov rsi, rax
    call try_range_split
    test eax, eax
    jnz .fin
.no_range:
    cmp qword [rsp+32], 0
    je .iter_check
    cmp qword [nthreads], 1
    jbe .iter_check
    mov rdi, [rsp+24]
    mov rsi, [rsp+16]
    call walk_wide
    jmp .fin
.iter_check:
    cmp r15, [rsp+16]
    jae .fin
    mov rdx, r15
    shl rdx, 4
    add rdx, [rsp+24]
    mov r12, [rdx+8]                 ; name
    movzx r13d, byte [r12-2]         ; raw d_type
    mov [rsp+56], r13                ; resolved type; calls below eat registers
    cmp r13b, DT_DIR
    je .isdir
    test r13b, r13b
    jnz .notdir
    call .mkpath                     ; DT_UNKNOWN: lstat, do not follow links
    test rbp, rbp
    js .next
    call resolve_type
    mov [rsp+56], rax
    cmp al, DT_DIR
    je .isdir
.notdir:
    xor r13d, r13d
    jmp .resolved
.isdir:
    mov r13d, 1
    call .mkpath
    test rbp, rbp
    js .next
.resolved:
    movzx edi, byte [rsp+56]
    call entry_pipeline
    test r13, r13
    jz .next
    mov rax, [depth_max]
    cmp qword [r14+f_deep], rax
    jae .next                        ; at the upper bound: print only, never open
    mov [r14+path_len], rbp
    mov rax, [r14+ign_entry]
    mov [r14+ign_len], rax
    mov rax, [rsp+40]
    mov [r14+TSTATE.parent_fd], rax  ; -1 if this directory is closed already
    mov [r14+TSTATE.child_name], r12
    call walk_dir
    mov [r14+path_len], rbx
    mov rax, [rsp+64]
    mov [r14+ign_len], rax
.next:
    inc r15
    jmp .iter_check

; mkpath: append the entry name (r12) to the display path in path_buf and,
; independently, to the repository-relative ignore match path in ign_buf.
; rbp = display entry length; [r14+ign_entry] = ignore match length. Joining
; is separator-aware: "/" never gains a second slash, "." gains one.
; Plain files that neither match nor carry ignore rules skip this: most
; entries are those. A base that still leaves room for NAME_MAX copies without
; a per-byte bound check; nearer the limit the append is measured first, and
; an entry that cannot fit is skipped by the caller instead of truncated.
.mkpath:
    lea rdi, [r14+path_buf]
    add rdi, rbx
    cmp rbx, PATH_MAX - NAME_MAX - 1
    jb .dfast
    mov rsi, r12                     ; deep base: measure name + separator
    xor ecx, ecx
.dlen:
    cmp byte [rsi+rcx], 0
    je .dlen_done
    inc rcx
    jmp .dlen
.dlen_done:
    mov rdx, rbx
    test rbx, rbx
    jz .dlen_nosep
    cmp byte [r14+path_buf+rbx-1], '/'
    je .dlen_nosep
    inc rdx
.dlen_nosep:
    add rdx, rcx
    cmp rdx, PATH_MAX
    jae .over
.dfast:
    test rbx, rbx
    jz .dnosep
    cmp byte [rdi-1], '/'
    je .dnosep
    mov byte [rdi], '/'
    inc rdi
.dnosep:
    mov rsi, r12
.dcp:
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    test al, al
    jnz .dcp
    lea rax, [r14+path_buf]
    sub rdi, rax
    dec rdi
    mov rbp, rdi                     ; display entry path length

    cmp qword [git_repo], 0
    jne .ign_copy
    mov qword [r14+ign_entry], 0     ; no ignore rules: keep the match path empty
    ret
.ign_copy:
    mov rcx, [r14+ign_len]
    lea rdi, [r14+ign_buf]
    add rdi, rcx
    cmp rcx, PATH_MAX - NAME_MAX - 1
    jb .ifast
    mov rsi, r12                     ; deep base: measure name + separator
    xor edx, edx
.ilen:
    cmp byte [rsi+rdx], 0
    je .ilen_done
    inc rdx
    jmp .ilen
.ilen_done:
    add rdx, rcx
    test rcx, rcx
    jz .ilen_nosep
    cmp byte [r14+ign_buf+rcx-1], '/'
    je .ilen_nosep
    inc rdx
.ilen_nosep:
    cmp rdx, PATH_MAX
    jae .over
.ifast:
    test rcx, rcx
    jz .inosep
    cmp byte [rdi-1], '/'
    je .inosep
    mov byte [rdi], '/'
    inc rdi
.inosep:
    mov rsi, r12
.icp:
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    test al, al
    jnz .icp
    lea rax, [r14+ign_buf]
    sub rdi, rax
    dec rdi
    mov [r14+ign_entry], rdi
    ret
.over:
    inc qword [r14+TSTATE.st_long]   ; --stats: the one site every overflow reaches
    mov rbp, -1                      ; too long to open: the caller skips it
    mov qword [r14+ign_entry], 0
    ret
.open_fail:
    inc qword [r14+TSTATE.st_unread] ; --stats: a child directory never opened
    jmp .fin
.fin:
    mov rdi, [rsp+40]
    test rdi, rdi
    js .closed
    mov rax, SYS_close
    syscall
.closed:
    dec qword [r14+f_deep]
    mov rax, [rsp+48]
    mov [r14+TSTATE.sc_top], rax     ; names, table and rules of this directory
    mov rax, [rsp]
    mov [r14+ig_nrules], rax
    mov rax, [rsp+8]
    mov [r14+ig_chain], rax
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
walk_dir.end_func:

; walk_range: execute a range group.  The group owns a sorted copy of its
; slice's table and names.  Directories are walked inline, in range order, so
; the range output stays contiguous and cannot depend on another worker.
    global walk_range:function (walk_range.end_func - walk_range)
walk_range:
    push rbx
    push rbp
    push r12
    push r13
    push r15
    sub rsp, 32
    mov rbx, [r14+path_len]          ; base path length
    mov rax, [r14+ign_len]
    mov [rsp+8], rax                 ; base ignore match length
    xor r15d, r15d
.loop:
    mov rax, [r14+cur_grp]
    mov rcx, [rax+GRP_N]
    cmp r15, rcx
    jae .done
    mov rdx, [rax+GRP_TAB]
    mov rax, r15
    shl rax, 4
    add rax, rdx
    mov r12, [rax+8]                 ; name record
    movzx r13d, byte [r12-2]         ; raw d_type
    mov [rsp+0], r13                 ; resolved type
    cmp r13b, DT_DIR
    je .isdir
    test r13b, r13b
    jnz .notdir
    call walk_dir.mkpath
    test rbp, rbp
    js .next
    call resolve_type
    mov [rsp+0], rax
    cmp al, DT_DIR
    je .isdir
.notdir:
    xor r13d, r13d
    jmp .resolved
.isdir:
    call walk_dir.mkpath
    test rbp, rbp
    js .next
    mov r13d, 1
.resolved:
    movzx edi, byte [rsp+0]
    call entry_pipeline
    test r13, r13
    jz .next
    mov rax, [depth_max]
    cmp qword [r14+f_deep], rax
    jae .next                        ; at the upper bound: print only, never open
    mov [r14+path_len], rbp
    mov rax, [r14+ign_entry]
    mov [r14+ign_len], rax
    mov qword [r14+TSTATE.parent_fd], -1
    mov [r14+TSTATE.child_name], r12
    call walk_dir
    mov [r14+path_len], rbx
    mov rax, [rsp+8]
    mov [r14+ign_len], rax
.next:
    inc r15
    jmp .loop
.done:
    add rsp, 32
    pop r15
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
walk_range.end_func:

; --stats: the block writer. The main thread is the only caller, after the
; workers' counters stopped changing (each increment precedes the group's
; mark_done, and emit_main returns only after every group is popped), so the
; sums need no atomics or locks. Every helper writes into stats_buf; the one
; write to fd 2 is best effort, because stderr is not part of the exit status.
; shortcut: the appends do not check the 1024-byte stats_buf; the worst case
;   is 526 bytes (13-byte header, 12 rows of a label, 20 digits and a newline,
;   a 23-byte completion), so grow it with any new counter.
    global stats_put:function (stats_put.end_func - stats_put)
stats_put:                              ; rsi = NUL-terminated string
    mov rdi, [stats_len]
    lea rdx, [stats_buf]
    add rdi, rdx
.loop:
    mov al, [rsi]
    test al, al
    jz .done
    mov [rdi], al
    inc rsi
    inc rdi
    jmp .loop
.done:
    lea rdx, [stats_buf]
    sub rdi, rdx
    mov [stats_len], rdi
    ret
stats_put.end_func:

    global stats_u64:function (stats_u64.end_func - stats_u64)
stats_u64:                              ; rax = value; appends its decimal form
    mov rdi, [stats_len]
    lea rcx, [stats_buf]
    add rdi, rcx
    mov r8, rdi                     ; first digit; digits are written reversed
    mov rcx, 10
.digit:
    xor edx, edx
    div rcx
    add dl, '0'
    mov [rdi], dl
    inc rdi
    test rax, rax
    jnz .digit
    lea rsi, [rdi-1]
.rev:
    cmp r8, rsi
    jae .done
    mov al, [r8]
    mov dl, [rsi]
    mov [r8], dl
    mov [rsi], al
    inc r8
    dec rsi
    jmp .rev
.done:
    lea rcx, [stats_buf]
    sub rdi, rcx
    mov [stats_len], rdi
    ret
stats_u64.end_func:

    global stats_flush:function (stats_flush.end_func - stats_flush)
stats_flush:                            ; write stats_buf to fd 2; errors are ignored
    push rbx
    xor ebx, ebx
.loop:
    mov rdx, [stats_len]
    cmp rbx, rdx
    jae .done
    mov rax, SYS_write
    mov edi, 2
    lea rsi, [stats_buf]
    add rsi, rbx
    sub rdx, rbx
    syscall
    test rax, rax
    jg .wrote
    cmp rax, -4                      ; -EINTR: retry without losing progress
    je .loop
    jmp .done                        ; a closed or full stderr changes nothing
.wrote:
    add rbx, rax
    jmp .loop
.done:
    mov qword [stats_len], 0
    pop rbx
    ret
stats_flush.end_func:

    global stats_full:function (stats_full.end_func - stats_full)
stats_full:                             ; complete traversal: sum every worker
    lea rdi, [stats_totals]
    xor eax, eax
    mov ecx, 12
    rep stosq
    mov rsi, [tstate_map]
    mov rcx, [nthreads]
    test rcx, rcx
    jz .block
.thread:
    mov rax, [rsi+TSTATE.st_enc]
    add [stats_totals+0], rax
    mov rax, [rsi+TSTATE.st_emit]
    add [stats_totals+8], rax
    mov rax, [rsi+TSTATE.st_pat]
    add [stats_totals+16], rax
    mov rax, [rsi+TSTATE.st_type]
    add [stats_totals+24], rax
    mov rax, [rsi+TSTATE.st_ig]
    add [stats_totals+32], rax
    mov rax, [rsi+TSTATE.st_hid]
    add [stats_totals+40], rax
    mov rax, [rsi+TSTATE.st_excl]
    add [stats_totals+48], rax
    mov rax, [rsi+TSTATE.st_meta]
    add [stats_totals+56], rax
    mov rax, [rsi+TSTATE.st_depth]
    add [stats_totals+64], rax
    mov rax, [rsi+TSTATE.st_long]
    add [stats_totals+72], rax
    mov rax, [rsi+TSTATE.st_sym]
    add [stats_totals+80], rax
    mov rax, [rsi+TSTATE.st_unread]
    add [stats_totals+88], rax
    add rsi, TSTATE_STRIDE
    dec rcx
    jnz .thread
.block:
    lea rsi, [s_hdr]
    call stats_put
    lea rbx, [stats_fields]
    mov r12d, 12
.field:
    mov rsi, [rbx]
    call stats_put
    mov rax, [rbx+8]
    mov rax, [stats_totals+rax]
    call stats_u64
    lea rsi, [s_nl]
    call stats_put
    add rbx, 16
    dec r12d
    jnz .field
    lea rsi, [s_complete]
    call stats_put
    jmp stats_flush
stats_full.end_func:

    global stats_zero:function (stats_zero.end_func - stats_zero)
stats_zero:                             ; --depth=..0: every counter is zero
    lea rdi, [stats_totals]
    xor eax, eax
    mov ecx, 12
    rep stosq
    jmp stats_full.block
stats_zero.end_func:

    global stats_stopped:function (stats_stopped.end_func - stats_stopped)
stats_stopped:                          ; rax = emitted: the three-line block
    push rax
    lea rsi, [s_hdr]
    call stats_put
    lea rsi, [s_emit]
    call stats_put
    pop rax
    call stats_u64
    lea rsi, [s_stopped]
    call stats_put
    jmp stats_flush
stats_stopped.end_func:
