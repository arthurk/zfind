# zfind

`zfind` is a parallel recursive filesystem search tool for Linux. It searches file and directory names for literal substrings, with deterministic output, smart-case matching, and options for filtering and scripting.

## Features

- **Parallel traversal:** Search directory trees concurrently.
- **Deterministic results:** Sort entries by name within each directory and emit them in depth-first order.
- **Smart-case matching:** Search case-insensitively by default; an uppercase ASCII character makes the search case-sensitive.
- **Literal matching:** Treat the pattern as a byte substring. Globs and regular expressions have no special meaning.
- **Flexible filtering:** Select entry types, prune exact basenames, skip hidden entries, or apply `.gitignore` rules in Git and Jujutsu repositories.
- **Script-friendly output:** Use NUL or a custom separator, limit the number of results, and control ANSI colors.
- **Paste-ready quoting:** Piped output stays byte-identical, while `--quote auto` wraps a path in shell quotes on a terminal so a pasted result is one argument, spaces and apostrophes included.
- **Persistent defaults:** Load options from an XDG-style configuration file, with command-line overrides.

## Quick start

```sh
# Find entries whose names contain "config"
zfind config

# List regular files whose names contain "cargo"
zfind --type f cargo

# Search while applying repository .gitignore rules
zfind --gitignore main

# Search from ./src for names containing "test"
zfind ./src test

# Pass results safely to another command
zfind --type f --separator='\0' log | xargs -0 grep -H "ERROR"

# Keep colors when viewing results in less
zfind --color=always config | less -R
```

## Installation

### Pre-built binary

Standalone binaries are published on the GitHub Releases page.

1. Download `zfind-linux-x86_64-v3` from the latest release.
2. Make it executable and install it:

   ```sh
   chmod +x zfind-linux-x86_64-v3
   sudo mv zfind-linux-x86_64-v3 /usr/local/bin/zfind
   ```

> [!NOTE]
> The release binary requires an **x86-64-v3** compatible processor. This includes support for AVX, AVX2, BMI1, BMI2, and MOVBE; Intel Haswell and AMD Excavator are examples of processor generations that support these instructions.

### Build from source

The repository includes a Nix flake for a reproducible development environment.

```sh
nix develop
make
```

The binary is written to `build/x86_64/zfind`.

## Usage

### Syntax

```text
zfind [OPTIONS] [PATH] [PATTERN]
```

`PATH` is an optional starting directory. It must come before `PATTERN`. `PATTERN` is an optional literal substring to search for in entry names. If omitted, `zfind` lists all entries that pass the active filters. Only one pattern is accepted.

The positional arguments are interpreted as follows:

| Command | Meaning |
| :--- | :--- |
| `zfind config` | Search the current directory for names containing `config`. |
| `zfind src` | Search for the pattern `src`. A bare directory name is not automatically treated as a path. |
| `zfind ./src` | Search from `./src`; the starting directory is not printed. |
| `zfind ./src test` | Search from `./src` for names containing `test`. |
| `zfind --path src` | Explicitly search from the bare directory `src`. |
| `zfind --absolute ./src` | Search from `./src` and print absolute paths. |
| `zfind -- ./src` | Search for the literal pattern `./src`, without path detection. |

When there is one positional argument, a token containing `/`, or exactly `.` or `..`, is tested as a starting directory. If it opens as a directory, it becomes `PATH`. If it fails with `ENOENT` or `ENOTDIR`, it is treated as `PATTERN`; other errors are reported. Use `--` to force a path-like token to be a pattern.

When there are two positional arguments, the first is always `PATH` and must be a directory. The second is `PATTERN`. Use `--path DIR` or `--path=DIR` to specify the starting directory explicitly; its value is always a path and is never treated as a pattern.

Options must appear before positional arguments. `--` must also appear before the first positional argument; it ends option parsing and disables path detection for the remaining argument. `--help` is an exception: it can appear anywhere before `--` and exits immediately without reading the configuration file.

### Common tasks

#### Match case explicitly

```sh
zfind test                       # Smart case: matches test, Test, TEST, etc.
zfind Test                       # Smart case: uppercase makes the match case-sensitive
zfind --case=sensitive test      # Force case-sensitive matching
zfind --case=insensitive TEST    # Force ASCII case-insensitive matching
zfind --case=smart test          # Restore smart case, including over a config setting
```

`--case` accepts one mode: `smart`, `sensitive`, or `insensitive`. If specified more than once, the last value wins.

#### Choose a starting directory

```sh
zfind ./src                      # Search from src; output paths start with ./src/
zfind ./src test                 # Search from src for names containing test
zfind --path src test            # Same search, with an explicit path option
zfind .                          # Search the current directory; output paths start with ./
zfind ..                         # Search the parent directory; output paths start with ../
```

The starting directory is a traversal root, not a result. It is never printed, and filters such as `--type`, `--no-hidden`, and `--exclude-name` apply to its descendants. Output preserves the spelling of the selected root, apart from redundant trailing slashes. For example, selecting `/` prints `/name`, not `//name`.

#### Filter entry types

```sh
zfind --type f                   # Real regular files only
zfind --type d                   # Real directories (output paths end in /)
zfind --type l                   # Every symlink, including dangling links
zfind --type broken              # Definitively broken symlinks only
zfind --type f --type d          # Regular files and directories, but no symlinks
zfind --type f --type l          # Regular files and every symlink
zfind --exclude-type d           # Everything except real directories
zfind --type l --exclude-type broken  # Symlinks that are not broken
```

See [Symlinks and type filters](#symlinks-and-type-filters) for the exact rules.

#### Exclude names and hidden entries

```sh
zfind --no-hidden TODO
zfind --exclude-name=target --exclude-name=dist bundle
zfind --exclude-name='a*b'       # Exact name a*b; this is not a glob
```

#### Use repository ignore rules

```sh
zfind --gitignore main
zfind --gitignore ./src main
```

`--gitignore` applies the supported `.gitignore` rules in recognized Git and Jujutsu repositories. The way the repository is discovered depends on whether you select a starting path; see [Gitignore support](#gitignore-support).

#### Use custom output separators and limits

```sh
# NUL-delimited output is safe for arbitrary filesystem names
zfind --type f --separator='\0' log | xargs -0 grep -H "ERROR"

# Tab-separated output, capped at 50 results
zfind --separator='\t' --limit=50 config

# Print no results
zfind --limit=0 config

# Print every result, overriding a configured limit
zfind --limit=none config
```

#### Use color with a pager

```sh
zfind config | less -R                 # Plain output: auto detects the pipe
zfind --color=always config | less -R  # Keep ANSI colors in the pager
```

## Options reference

All options must appear before the positional arguments, except `--help`, which is accepted anywhere before `--`.

| Option | Value | Default | Description |
| :--- | :--- | :--- | :--- |
| `--help` | — | — | Print help and exit. Does not read configuration files. |
| `--case` | `smart`, `sensitive`, `insensitive` | `smart` | Select the pattern-matching case mode. Accepts `--case MODE` or `--case=MODE`; repeated uses are last-wins. |
| `--hidden` / `--no-hidden` | — | Hidden entries included | Include hidden entries or prune them from traversal. The flags conflict if both are given in the same source. |
| `--gitignore` / `--no-gitignore` | — | Off | Enable or disable `.gitignore` processing. The flags conflict if both are given in the same source. |
| `--path` | `DIR` | Current directory | Set the starting directory. Accepts `--path DIR` or `--path=DIR`; may be used only once. The value must be non-empty and name an accessible directory. |
| `--absolute` / `--relative` | — | Relative | Prefix output paths with the current directory, as `getcwd(2)` reports it, keeping the PATH spelling unchanged; `..` and symlinks are never resolved. An absolute PATH already prints absolute paths. `--relative` selects the default. The flags conflict if both are given in the same source. |
| `--type` | `f`, `file`, `d`, `dir`, `directory`, `l`, `symlink`, `broken` | All entry types | Include regular files, real directories, symlinks, or broken symlinks. Repeatable; accepts `--type=VALUE`. See [Symlinks and type filters](#symlinks-and-type-filters). |
| `--exclude-type` | `f`, `file`, `d`, `dir`, `directory`, `l`, `symlink`, `broken` | None | Exclude selected types from output. Repeatable and additive across the config file and command line. Accepts `--exclude-type=VALUE`. |
| `--exclude-name` | `NAME` | None | Prune entries with this exact basename. Repeatable; up to 64 unique values across the config file and command line. |
| `--separator` | `STR` | `\n` | Terminate each result with the decoded separator, from 1 to 64 bytes. Supports `\n`, `\t`, `\r`, `\0`, and `\\`. |
| `--jsonl` | — | Off | Emit one JSON object per result, `{"path":"…","type":"file|dir|symlink|other"}`, one per line. No trailing `/` on directories, no color or quoting. Invalid UTF-8 bytes become U+FFFD. Requires a single-newline separator; command-line only. See [JSON Lines output](#json-lines-output). |
| `--stats` | — | Off | Print traversal and filtering counters to stderr after the search; stdout and the exit code are unchanged. Command-line only. See [Statistics](#statistics). |
| `--limit` | `N` or `none` | `none` | Print at most `N` results. `0` prints no results; `none` means unlimited. `N` may be any whole number up to `18446744073709551615`. |
| `--depth` | `..MAX`, `MIN..MAX`, `MIN..`, `N`, or `all` | `all` | Bound the descendant depths printed and walked. A bare `N` means `..N`. Accepts `--depth RANGE` or `--depth=RANGE`; repeated uses are last-wins and `--depth=all` cancels a configured bound. See [Depth ranges](#depth-ranges). |
| `--color` | `auto`, `always`, `never` | `auto` | Control ANSI styling. `auto` uses terminal and environment checks; `always` forces color; `never` disables it. Accepts `--color=WHEN`. |
| `--quote` | `auto`, `always`, `never` | `auto` | Shell-quote results so a pasted path is one argument. `auto` quotes only when stdout is a terminal, `always` quotes unconditionally, `never` prints paths as they are. Accepts `--quote=WHEN`. |
| `--config` | `PATH` | Automatic lookup | Load the configuration file at `PATH`. Relative paths are resolved from the current working directory. The file must exist. |
| `--no-config` | — | Off | Ignore all configuration files for this run. |
| `--show-config` | — | — | Print the resolved configuration and exit immediately: built-in defaults are commented out, settings you supplied are not. Command-line only. |
| `--` | — | — | End option parsing and disable automatic path detection. The remaining argument is treated as the literal pattern. |

## Search and traversal behavior

### Pattern matching

- Matching is performed against each entry's **basename**, not its full path.
- Patterns are literal byte substrings. `*`, `?`, and regular-expression syntax have no special meaning.
- Smart case is the default. Matching is ASCII case-insensitive unless the pattern contains at least one uppercase ASCII character (`A`–`Z`), which makes it case-sensitive.
- `--case=sensitive` compares bytes exactly. `--case=insensitive` folds only ASCII letters (`A`–`Z` to `a`–`z`). Non-ASCII bytes are compared verbatim; there is no Unicode normalization or case folding.
- `--case` affects only `PATTERN`. It does not affect `--exclude-name` or `.gitignore` matching.

### Hidden entries

Hidden entries are included by default. An entry is hidden when its name begins with a dot (`.`); this includes directories such as `.git` and files such as `.env`.

`--no-hidden` prunes hidden files and directories. A pruned directory is not traversed. `--hidden` explicitly selects the default behavior and can override a configured `--no-hidden`. Combining `--hidden` and `--no-hidden` in the same source is an error.

### Symlinks and type filters

`zfind` does not descend into symlinked directories found during traversal. A symlink explicitly supplied as the starting directory is followed; output retains the symlink's spelling, while repository discovery and ignore matching use its physical filesystem location.

Without `--type`, all entry types are listed, including special files. The four categories are independent, and repeating `--type` selects their union:

| Type | Meaning |
| :--- | :--- |
| `f`, `file` | Real regular-file entries. A symlink to a regular file does not match. |
| `d`, `dir`, `directory` | Real directory entries. A symlink to a directory does not match. Directory results end with `/`. |
| `l`, `symlink` | Every symlink, whatever its target: links to files, links to directories, dangling links, and links whose target cannot be checked. Symlinks are printed without a trailing slash and are never traversed. |
| `broken` | Symlinks whose target is definitively broken. This is a subset of `l`, not a separate entry kind. |

Adding a value never removes an entry an earlier value selected. `--type f --type l` includes real regular files and every symlink, including links to directories and dangling links; `--type f --type d` selects real files and real directories and no symlinks. A link to a socket, FIFO, or device matches `l` but no other category.

A link is classified as broken only when its target is known not to exist: the target is missing (`ENOENT`), a path component is not a directory (`ENOTDIR`), the link chain loops (`ELOOP`), or the target path is too long (`ENAMETOOLONG`). A link that cannot be checked because of permissions, I/O errors, or a stale mount is not considered broken, and a link to a device, socket, or FIFO that resolves is not broken either. Because a missing target cannot be classified as a file or a directory, `zfind` does not try to guess whether a broken link once pointed to one: `broken` matches all definitively broken symlinks.

Every broken symlink is a symlink, so `--type l --type broken` is equivalent to `--type l`; `--type f --type broken` adds broken links to the regular-file results. Values are lowercase and exact. A value can be written as `--type VALUE` or `--type=VALUE`, and the accepted spellings are exactly `f`, `file`, `d`, `dir`, `directory`, `l`, `symlink`, and `broken`; `b`, empty values, uppercase variants, and other words are usage errors. The option consumes the next argument as its value, even when it begins with `-`.

### Type exclusions

`--exclude-type` removes matching entries from the output after the inclusion filter is applied. If no `--type` is specified, it filters the default set of all entry types.

It accepts the same values and matches exactly the same entries as `--type`, with these consequences:

- `--exclude-type f` removes real regular files. It does not remove symlinks to regular files.
- `--exclude-type d` removes real directories. It does not remove symlinks to directories.
- `--exclude-type l` removes every symlink, including broken symlinks.
- `--exclude-type broken` removes only definitively broken symlinks; all other symlinks remain.

`--type symlink --exclude-type broken` selects the symlinks that are not broken. `--type broken --exclude-type symlink` is valid and returns no results. Repeated values accumulate and form a union. The same canonical category in both `--type` and `--exclude-type` is a usage error, even when different spellings are used (`--type f --exclude-type file`); overlapping but different categories such as `l` and `broken` are not a conflict. Unlike `--exclude-name`, `--exclude-type` does not prune traversal: an excluded directory is still traversed, and its children can still be printed.

### Basename exclusions

`--exclude-name NAME` prunes any entry whose basename exactly matches `NAME`.

- Matching is case-sensitive and bytewise, regardless of `--case`.
- `NAME` must not be empty or contain `/`.
- Globs, regular expressions, Unicode normalization, and backslash escapes are not interpreted.
- A matching directory is neither printed nor traversed.
- Exclusions take precedence over `.gitignore` negation patterns (`!`). If a directory is excluded, its `.gitignore` file is never read.

Up to 64 unique `--exclude-name` values may be specified across the configuration file and command line.

## Gitignore support

By default, `.gitignore` files are not read. The `.git/` and `.jj/` directories are traversed like ordinary directories unless `--gitignore` is enabled.

With `--gitignore`, `zfind` applies its supported Git-style ignore rules in recognized Git and Jujutsu repositories.

### Repository discovery

Repository discovery depends on how the search root is selected:

- **No selected path:** The current working directory must contain a `.git` or `.jj` entry. Parent directories are not searched.
- **Selected path:** `zfind` walks upward from the selected directory's actual filesystem location and uses the nearest repository marker. A `.git` directory, a regular `.git` file, or a `.jj` directory is a marker.

The current working directory's repository is not used when a different path is selected. If both `.git` and `.jj` exist at the same level, ignore processing is enabled once. If no repository marker is found, ignore processing remains inactive.

For example, when the current directory is `repo/sub`:

```sh
zfind --gitignore      # Does not search parents for repo/.git or repo/.jj
zfind . --gitignore    # Selected path: discovers the enclosing repository
```

### Rule loading and traversal

- For a selected path, `.gitignore` files from the repository root through the selected directory's parent are loaded in parent-to-child order.
- The selected directory's own `.gitignore` applies to its descendants. Before traversal, ancestor rules are checked against the selected directory itself; if it is ignored, the command succeeds with no results.
- For a selected symlink root, repository discovery and ignore matching use its physical location, but output keeps the symlink spelling. For example, if `link` points to `repo/sub`, a `/sub/build/` rule applies to `link/build/`.
- When ignore processing is active, `.git` and `.jj` metadata directories are never listed, traversed, or counted, even when `--hidden` is used. Selecting a path equal to or below one of these metadata directories produces no results.
- `.gitignore` files are read as traversal proceeds. Rules in deeper directories override inherited parent rules.

### Supported patterns and limits

Supported pattern features:

- Negation prefixes (`!`)
- `*` and `?` wildcards
- Root-anchored patterns such as `/pattern`
- Directory-only patterns such as `pattern/`
- Leading and trailing glob stars, such as `**/foo` and `foo/**`

The implementation has these limits:

- A `.gitignore` file larger than **65,535 bytes** is an error naming the file; the run exits 1.
- A `.gitignore` file with more than **1,024** rule patterns is an error naming the file; the run exits 1.

The following features are not supported:

- Character classes such as `[a-z]`.
- Backslash escapes such as `\#` or `\*`.
- Global ignore files such as `~/.config/git/ignore`.
- `.git/info/exclude` and `.ignore` files.

## Output

### Ordering and paths

Results are deterministic. Entries are sorted lexicographically by name within each directory and emitted in depth-first traversal order.

Results are descendants of the selected starting directory; the starting directory itself is never printed. Without an explicit starting path, output is relative to the current directory (`src/main.c`, `build/`). Selecting `./src` preserves that prefix (`./src/main.c`); selecting `.` prints paths such as `./main.c`; selecting `/` prints `/main.c` without a doubled slash. Absolute roots retain their absolute prefix. Redundant trailing slashes are removed from the selected root.

Directory results end with `/`. Symlinks never end with `/`, even when they point to directories.

`--absolute` prefixes the printed root with the current working directory as `getcwd(2)` reports it, which is the physical path (`pwd -P`). The selected root spelling follows unchanged after that prefix: with `.` only the prefix is printed, `./src` adds `/src`, `..` stays literal (`/home/u/proj/../main.c`), and a symlinked root keeps its name. An absolute PATH already prints absolute paths, so `--absolute` changes nothing there. `--relative` is the default and keeps output relative to the selected root; the two flags conflict within one source, and the command line overrides the configuration file.

### Separators

Every result, including the last, is followed by the selected separator. If there are no results, `zfind` writes zero bytes.

Use `--separator STR` or `--separator=STR` to choose a delimiter. The decoded separator must be between 1 and 64 bytes. The recognized escape sequences are `\n`, `\t`, `\r`, `\0`, and `\\`. Other characters, including literal control characters, are used as-is; unrecognized backslash sequences are rejected. The option consumes the next argument as its value, even if it begins with `-`.

> [!WARNING]
> Do not pass an actual NUL byte in a shell argument. For example, Bash truncates `$'\0'` at the NUL byte, resulting in an empty argument. Pass the two-character escape sequence instead:
>
> ```sh
> zfind --separator='\0' pattern
> ```
>
> NUL is the only byte that cannot appear in a POSIX filesystem path, so NUL-delimited output is the only separator mode that is unambiguous for every possible path.

### JSON Lines output

`--jsonl` makes every result one self-contained JSON object on its own line, in the same order and with the same filtering as the default output:

```sh
zfind --jsonl --type f config | jq -r 'select(.type=="file") | .path'
```

This is JSON Lines, one object per line, not a JSON array and not pretty-printed. Each line contains exactly two keys, in this order: `path` and `type`. The `path` value is the ordinary printed path, so `--absolute`, the root spelling rules and `--depth` apply unchanged. The `type` value is `file` for a regular file, `dir` for a directory, `symlink` for a symlink (including a broken one) and `other` for anything else, including FIFOs, sockets, devices and an entry whose type cannot be resolved. Directories never carry a trailing `/`; `"type":"dir"` says it instead.

The separator must be exactly one newline. `--jsonl` with any other `--separator` value fails with `zfind: cannot combine --jsonl and --separator`; an explicit `--separator='\n'` is allowed. `--color` and `--quote` are ignored under `--jsonl`, so the output carries no ANSI escapes and no shell quotes; the JSON escaping is the quoting. `--jsonl` is command-line only and is rejected in a configuration file.

A `"` or `\` in a path is backslash-escaped, and the control bytes `\b`, `\t`, `\n`, `\f`, `\r` and other bytes below `0x20` become their JSON escapes (`\u00XX`). Well-formed UTF-8 passes through byte-for-byte, while each byte of an invalid sequence becomes U+FFFD (`EF BF BD`), so every line is valid JSON. `--separator='\0'` remains the exact-byte mode when the bytes must survive unchanged. `--limit N` still yields an exact byte prefix of an unlimited run, and an empty result writes zero bytes and exits 0.

### Statistics

`--stats` prints a fixed counter block to stderr after the search. stdout stays byte-identical to the same run without the flag, and the exit code does not change:

```sh
zfind --stats TODO
```

```text
zfind: stats
  encountered: 8421
  emitted: 134
  filtered pattern: 7894
  filtered type: 138
  filtered gitignore: 206
  filtered hidden: 44
  filtered exclude-name: 3
  filtered metadata: 2
  filtered depth: 0
  filtered path-too-long: 0
  symlinks not followed: 8
  unreadable dirs: 0
  completion: complete
```

Every line is printed even when its counter is zero, so the output shape never changes. Every encountered entry gets exactly one disposition, and the counters close for a completed traversal:

```text
encountered = emitted + pattern + type + gitignore + hidden
            + exclude-name + metadata + depth + path-too-long
```

`symlinks not followed` and `unreadable dirs` are informational and outside that identity.

A numeric `--limit` that is reached prints only three lines, because the writer stops the workers mid-walk and any traversal count would be a racy snapshot:

```text
zfind: stats
  emitted: 100
  completion: stopped (result limit reached)
```

`--limit 0` prints the same block with `emitted: 0`. `--depth=..0` prints the complete all-zero block: the starting path is validated and nothing is enumerated. When both apply, the limit wins.

The block is written to stderr, so `2>&1` interleaves it with the results; redirect or discard stderr to keep the result stream clean. A failed stderr write is ignored and the exit code is unchanged. `--stats` is command-line only and is rejected in a configuration file; `--show-config` prints a commented note line for it. `--stats` and `--jsonl` combine: JSON Lines on stdout, counters on stderr.

### Result limits

`--limit N` stops after emitting at most `N` results. The result stream is an exact byte-for-byte prefix of an unlimited search run.

- `--limit 0` emits no results.
- `--limit N`, where `N` is positive, emits at most `N` results.
- `--limit none` disables the limit. This is the built-in default and overrides a limit set in the configuration file.

`N` is a whole number from `0` through `18446744073709551615`. The value `none` is lowercase. `--limit` consumes the next argument as its value.

### Depth ranges

`--depth RANGE` bounds which descendant levels are printed and walked. Depth is the number of directory edges below the selected starting directory: the root itself is depth 0 and is never printed, its direct children are depth 1, and so on.

| Range | Meaning |
| :--- | :--- |
| `..MAX` | Include depths 0 through `MAX`. |
| `MIN..MAX` | Include depths `MIN` through `MAX`. |
| `MIN..` | Include depth `MIN` and everything deeper. |
| `N` | A bare depth, exactly `..N`: include depths 0 through `N`. |
| `all` | No depth bound (the default). |

Bounds are inclusive. The lower bound filters output only: `zfind` still walks shallower directories to reach it, so `--depth=4..` hides depths 1-3 but keeps walking deeper. The upper bound prunes traversal: a directory at `MAX` is printed when it passes the other filters but is never opened, so nothing below it is read or printed. `--depth=..0` validates the starting path and then exits 0 without enumerating it; `0..0` is valid and prints nothing. `--depth=2..2` is an ordinary inclusive range.

Both `--depth RANGE` and `--depth=RANGE` are accepted, and the option consumes the next argument greedily. A non-empty value with no `..` is a bare depth `N`, a shortcut for `..N`; it is always a maximum, never a minimum. Endpoints are whole numbers from `0` through `18446744073709551615`. The value is a scalar setting: the last `--depth` wins, the configuration file applies before the command line, and `--depth=all` cancels a configured bound. `..`, a negative or overflowing endpoint, malformed ranges, and `MIN > MAX` are usage errors; `all` is lowercase. `--limit` still counts results after the depth filter.

Searching from the parent of a `tree/` directory containing `a/b/c` and `top`:

```sh
zfind --depth=..2 --path tree      # tree/a/, tree/a/b/, tree/top
zfind --depth=2 --path tree        # identical: a bare depth is ..2
zfind --depth=2.. --path tree      # tree/a/b/, tree/a/b/c
zfind --depth=2..2 --path tree     # tree/a/b/
zfind --depth=..0 --path tree      # nothing; validates tree and exits 0
```

### Color

`--color WHEN` styles results for terminal reading.

| Element | Style |
| :--- | :--- |
| Directory path components | Cyan (`ESC[36m`) |
| Matching text in the basename | Bold and reverse video (`ESC[1;7m`) |
| Other text | Terminal default |

Only the basename is highlighted; directory components are not searched. Highlighting uses the same smart-case and ASCII case-folding rules as the search, merges adjacent matched spans, and preserves the original bytes and casing. For directory results, the directory path is cyan, except that matching bytes in the directory basename use the match style. The trailing slash is cyan. Symlinks are styled like files.

`auto` (the default) emits color only when stdout is a terminal, `NO_COLOR` is unset or empty, and `TERM` is set to a value other than `dumb`. If `TERM` is unset, output is plain. `always` emits ANSI styling even when output is piped or redirected. `never` disables styling.

The mode is resolved once at startup. Command-line settings override the configuration file. Environment and terminal checks apply only to `auto`; `--color=always` therefore overrides `NO_COLOR` and `TERM=dumb`.

The configuration file accepts `--color auto` and `--color never`, but not `--color always`. This prevents a global setting from unexpectedly adding escape sequences to scripts and pipelines. Setting `always` in the configuration file is an error.

### Quoting

`--quote WHEN` shell-quotes each result, so a path with a space, an apostrophe or a parenthesis can be pasted into `cp`, `rm` or `mv` as one argument. Quoting never changes what a pipe sees: with the default `auto`, a pipe receives exactly the bytes it received before this option existed.

A path is wrapped only when it contains a byte outside the bare set:

- `A-Z`, `a-z`, `0-9`, `.`, `_`, `+`, `/`, `,`, `:`, `@`, `%`, `-`
- every byte `>= 0x80`, so `Café/` prints unquoted

A path whose first byte is `-` is quoted too, but its spelling is left alone: quoting does not stop option parsing, so pass `--` in that case.

| Path contains | Wrapped in | Inside the quotes |
| :--- | :--- | :--- |
| none of `"`, `$`, `` ` ``, `!`, `\` | `"` | the original bytes, nothing escaped |
| any of `"`, `$`, `` ` ``, `!`, `\` | `'` | the original bytes, except that each `'` is written as `'\''` |

The wrapper goes around the whole printed path, including a directory's trailing `/`, and only when the path needs it: `notes.txt` and `reports/2026-01-15/` stay bare, while `"quarterly report (Q1)/"` is quoted. The separator is never quoted. Bytes such as a newline or a tab are quoted and left literal inside the quotes; `$'...'` quoting is not implemented.

`auto` (the default) quotes only when stdout is a terminal. Only that test decides: quoting is not decoration, so `NO_COLOR`, `TERM=dumb` and an unset `TERM` change nothing. `always` quotes even when output is piped, and `never` prints paths as they are. The mode is resolved once at startup, the last `--quote` wins, and the command line overrides the configuration file.

Quoting combines with `--color`: the quotes sit outside the styled spans, and a `'` inside a highlighted match expands inside that span, so the highlighted run displays `'\''` — four extra glyphs that still paste correctly. `--limit` measures the quoted length, and its output stays a byte-for-byte prefix of an unlimited run. `--absolute` quotes the absolute path, and `--separator='\0'` with `--quote=always` is allowed: the path is quoted, then NUL, which is pointless for `xargs` but harmless.

## Configuration

`zfind` can read default options from one configuration file. Built-in defaults are applied first, then the configuration file, then command-line options.

### File lookup

At most one configuration file is loaded. The lookup order is:

1. `--config PATH`. Relative paths are resolved from the current working directory, and the file must exist.
2. `$XDG_CONFIG_HOME/zfind/config`, when `XDG_CONFIG_HOME` is set to a non-empty absolute path.
3. `$HOME/.config/zfind/config`, when `HOME` is set and non-empty.

If no default configuration file is available, `zfind` uses its built-in defaults. `--no-config` skips configuration loading. `--help` never reads a configuration file.

A configuration file must be readable and no larger than **65,536 bytes**. An unreadable file, oversized file, or syntax error stops the search and reports the file and line where applicable. For example:

```text
zfind: /home/user/.config/zfind/config:3: unknown option
```

### File format

The configuration file is line-oriented. Each non-blank line contains one option, using the same forms as the command line: `--name`, `--name=value`, or `--name value`.

```ini
# ~/.config/zfind/config

# Matching and traversal
--case=insensitive
--no-hidden
--gitignore

# Default exclusions
--exclude-name=node_modules
--exclude-name=.venv
--exclude-name="build output"

# Output
--separator='\n'
--limit 500
--color auto
```

Rules:

- Lines whose first non-whitespace character is `#` are comments. Inline comments are not supported; `#` elsewhere is part of the value.
- Values may be enclosed in single or double quotes. Quotes preserve leading and trailing whitespace and are removed when parsing; the enclosing quote character cannot appear inside the value.
- Shell variables, tilde expansion, globs, and command substitutions are not expanded. Backslashes are passed to the option handler, so `--separator='\t'` is decoded by the separator option.
- Short options, positional paths or patterns, `--`, `--path`, `--help`, `--config`, `--no-config`, `--show-config` and `--stats` are not allowed in the configuration file.
- `--color always` is not allowed in the configuration file. Use `auto` or `never` instead.
- `--quote always` is not allowed in the configuration file, for the same reason: use `auto` or `never` instead.

### Precedence and merging

Options are evaluated in this order: **built-in defaults → configuration file → command line**.

| Option group | Merge behavior | Rule |
| :--- | :--- | :--- |
| Hidden, Gitignore and path-spelling modes | CLI overrides config | Conflicting flags in the same source are errors. A CLI mode replaces the configured mode. |
| Scalar options: `--case`, `--separator`, `--limit`, `--depth`, `--color`, `--quote` | Last value wins | A command-line value replaces the configured value. Use `--case=smart`, `--limit=none` or `--depth=all` to undo a configured setting. `--limit=0` still means no results. |
| `--type` | CLI set replaces config set | If the CLI specifies any `--type`, all configured `--type` values are ignored for that run. Repeated values within one source accumulate. |
| `--exclude-name` and `--exclude-type` | Cumulative set union | Config and CLI values are combined; duplicates are removed. The combined set can contain at most 64 unique `--exclude-name` values. A canonical type category present in both the merged `--type` and `--exclude-type` sets is an error. |

`--exclude-type` values accumulate across the configuration file and command line. For example, a configured `--exclude-type l` and a command-line `--exclude-type directory` exclude every symlink and every real directory. Values are normalized to their canonical category before merging, so a configured `--type f` and a command-line `--exclude-type file` conflict even though the spellings differ.

Use `--no-config` when a command must ignore all configured defaults, including exclusions.

### Inspecting configuration

Use `zfind --show-config` to print the effective resolved configuration: the configuration source header, then every option, with built-in defaults commented out and settings you supplied uncommented. Output is valid configuration file syntax and can be redirected directly into a configuration file. `--show-config` does not traverse the filesystem.

With no configuration file and no options, every option line is a comment:

```text
# Configuration source: none (built-in defaults)
# Commented-out lines are built-in defaults; uncommented lines are set by you

# --case=smart
# --color=auto
# --limit=none
# --quote=auto
# --separator='\n'
# --hidden
# --no-gitignore
# --relative
```

Settings from the configuration file or the command line move to an uncommented block below the defaults, in the same fixed order. Each option appears exactly once, even when you wrote a value equal to the built-in default:

```text
# Configuration source: /home/arthur/.config/zfind/config
# Commented-out lines are built-in defaults; uncommented lines are set by you

# --case=smart
# --color=auto
# --limit=none
# --quote=auto
# --separator='\n'
# --hidden
# --no-gitignore
# --relative

--exclude-name=.direnv
--exclude-name=.git
--exclude-name=.pytest_cache
--exclude-name=__pycache__
```

`--color always` and `--quote always` are command-line only, so a dump taken with either keeps that line commented, with a note:

```text
# --color=always (command line only, not allowed in a config file)
```

## Release workflow

To create a release:

1. Merge the changes to `main` and make sure CI passes.
2. Create and push an annotated version tag:

   ```sh
   git tag -a v1.0.0 -m "v1.0.0"
   git push origin v1.0.0
   ```

3. The tag workflow builds the project, runs the test suite, and creates a draft GitHub Release with the `zfind-linux-x86_64-v3` binary and its `.sha256` checksum. The tag must match `vMAJOR.MINOR.PATCH` and point to a commit on `main`; otherwise, the workflow aborts. Review the assets, add release notes, and publish the draft.

## Disclaimer

This project uses LLM-based coding agents for much of its implementation and experimentation. A human defines the goals, architecture, and review criteria, and reviews all contributions before they are merged.
