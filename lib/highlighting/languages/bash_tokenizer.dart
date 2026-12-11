import '../token.dart';
import '../tokenizer.dart';

/// Regex-based tokenizer for Bash/shell scripts.
///
/// Produces tokens with absolute offsets for a given text range.
class BashTokenizer extends MultilineTokenizer {
  /// Shell keywords
  static const _keywords = {
    'if',
    'then',
    'else',
    'elif',
    'fi',
    'case',
    'esac',
    'for',
    'while',
    'until',
    'do',
    'done',
    'in',
    'function',
    'select',
    'time',
    'coproc',
  };

  /// Shell builtins and common commands
  static const _builtins = {
    // Shell builtins
    'alias',
    'bg',
    'bind',
    'break',
    'builtin',
    'caller',
    'cd',
    'command',
    'compgen',
    'complete',
    'compopt',
    'continue',
    'declare',
    'dirs',
    'disown',
    'echo',
    'enable',
    'eval',
    'exec',
    'exit',
    'export',
    'fc',
    'fg',
    'getopts',
    'hash',
    'help',
    'history',
    'jobs',
    'kill',
    'let',
    'local',
    'logout',
    'mapfile',
    'popd',
    'printf',
    'pushd',
    'pwd',
    'read',
    'readarray',
    'readonly',
    'return',
    'set',
    'shift',
    'shopt',
    'source',
    'suspend',
    'test',
    'times',
    'trap',
    'type',
    'typeset',
    'ulimit',
    'umask',
    'unalias',
    'unset',
    'wait',
    // Common external commands
    'cat',
    'chmod',
    'chown',
    'cp',
    'curl',
    'cut',
    'date',
    'df',
    'diff',
    'du',
    'find',
    'grep',
    'head',
    'less',
    'ln',
    'ls',
    'man',
    'mkdir',
    'mktemp',
    'more',
    'mv',
    'ps',
    'rm',
    'rmdir',
    'rsync',
    'scp',
    'sed',
    'sort',
    'ssh',
    'tail',
    'tar',
    'tee',
    'touch',
    'tr',
    'uniq',
    'wc',
    'wget',
    'which',
    'xargs',
  };

  /// Boolean literals
  static const _literals = {'true', 'false'};

  /// Patterns
  static final _lineComment = RegExp(r'#.*');
  static final _variable = RegExp(
    r'\$(?:\{[^}\n]+\}|[a-zA-Z_][a-zA-Z0-9_]*|\d+|[@*#?$!-])',
  );
  static final _number = RegExp(r'\b(?:0x[0-9a-fA-F]+|0[0-7]*|[0-9]+)\b');
  static final _identifier = RegExp(r'[a-zA-Z_][a-zA-Z0-9_]*');

  /// `<<WORD`, `<<-WORD`, `<<'WORD'`, `<<"WORD"`. Excludes here-strings
  /// (`<<<`) and arithmetic shifts like `1<<2` (delimiter must start with a
  /// letter or underscore and not follow a digit).
  static final _hereDocStart = RegExp(
    r"""(?<![<\d])<<(?!<)-?\s*(['"]?)([A-Za-z_]\w*)\1""",
  );

  /// Openings of quoted strings, which may span lines. A here-doc delimiter
  /// is a word, so [Multiline.delimiter] tells the two apart.
  static const _quotes = [r"$'", '"', "'", '`'];

  @override
  List<Token> tokenize(String text, int start, int end) {
    final tokens = <Token>[];
    _scan(text, start, end, tokens, findMultiline(text, start));
    return tokens;
  }

  @override
  Multiline? scanMultiline(String text, int from, int start) =>
      _scan(text, from, start, null, null);

  /// Scans [text] from [pos] to [end], adding tokens to [tokens] if given,
  /// and returns the string or here-doc still open at [end]. [open] is the
  /// one open at [pos].
  ///
  /// tokenize and scanMultiline share this scan, so where a construct
  /// starts and ends never depends on where the range starts.
  Multiline? _scan(
    String text,
    int pos,
    int end,
    List<Token>? tokens,
    Multiline? open,
  ) {
    void add(TokenType type, int from, int to) {
      if (to > from) tokens?.add(Token(type, from, to));
    }

    /// Colors the here-doc body from [pos] up to its [delimiter] line and
    /// moves past that line; false if the body is still open at [end].
    bool hereDocBody(String delimiter) {
      final line = _delimiterLine(text, pos, end, delimiter);
      if (line == -1) {
        add(.string, pos, end);
        return false;
      }
      add(.string, pos, line);
      pos = findLineEnd(text, line, text.length) + 1;
      return true;
    }

    /// Colors the string whose body starts at [bodyStart] and moves past
    /// it; false if it is still open at [end].
    bool string(int from, int bodyStart, String quote) {
      final close = _quotedEnd(text, bodyStart, quote);
      if (close == -1 || close > end) {
        add(.string, from, end);
        return false;
      }
      add(.string, from, close);
      pos = close;
      return true;
    }

    if (open != null) {
      final delimiter = open.delimiter!;
      final done = _quotes.contains(delimiter)
          ? string(pos, pos, delimiter)
          : hereDocBody(delimiter);
      if (!done) return open;
    }

    String? hereDoc; // started on this line; its body starts on the next
    while (pos < end) {
      final c = text[pos];

      if (c == '\n') {
        pos++;
        if (hereDoc != null) {
          if (!hereDocBody(hereDoc)) return Multiline(hereDoc);
          hereDoc = null;
        }
        continue;
      }

      // Skip whitespace
      if (isWhitespace(text, pos)) {
        pos++;
        continue;
      }

      // Escaped character (\" is no string, \<newline> continues the line)
      if (c == r'\') {
        pos += 2;
        continue;
      }

      // Line comment (also the shebang); # inside a word is no comment
      if (c == '#' && _wordStart(text, pos)) {
        final match = _lineComment.matchAsPrefix(text, pos)!;
        final endPos = match.end > end ? end : match.end;
        add(.lineComment, pos, endPos);
        pos = endPos;
        continue;
      }

      // Here-doc start (only the first on a line gets a body)
      if (matchesAt(text, pos, '<<')) {
        final match = _hereDocStart.matchAsPrefix(text, pos);
        if (match != null) {
          add(.keyword, pos, match.end);
          hereDoc ??= match.group(2);
          pos = match.end;
          continue;
        }
      }

      // Variable $VAR, ${VAR}, $1, $@, etc.
      if (c == r'$' && pos + 1 < text.length && text[pos + 1] != '(') {
        final match = _variable.matchAsPrefix(text, pos);
        if (match != null) {
          add(.variable, pos, match.end);
          pos = match.end;
          continue;
        }
      }

      // Quoted string: $'...', "...", '...' (no escapes), `...`. One that
      // never closes is no string.
      final quote = _quoteAt(text, pos);
      if (quote != null) {
        final bodyStart = pos + quote.length;
        if (_quotedEnd(text, bodyStart, quote) == -1) {
          pos = bodyStart;
          continue;
        }
        if (!string(pos, bodyStart, quote)) return Multiline(quote);
        continue;
      }

      // Number
      final numMatch = _number.matchAsPrefix(text, pos);
      if (numMatch != null) {
        add(.number, pos, numMatch.end);
        pos = numMatch.end;
        continue;
      }

      // Identifier (keyword, builtin, or plain)
      final identMatch = _identifier.matchAsPrefix(text, pos);
      if (identMatch != null) {
        final word = identMatch.group(0)!;
        final type = _keywords.contains(word)
            ? TokenType.keyword
            : _literals.contains(word)
            ? TokenType.literal
            : _builtins.contains(word)
            ? TokenType.type
            : TokenType.plain;
        add(type, pos, identMatch.end);
        pos = identMatch.end;
        continue;
      }

      // Test brackets [[ and ]]
      if (matchesAt(text, pos, '[[') || matchesAt(text, pos, ']]')) {
        add(.keyword, pos, pos + 2);
        pos += 2;
        continue;
      }

      // Skip other characters
      pos++;
    }
    return null;
  }

  /// Whether a word starts at [pos]: at a line start, or after whitespace
  /// or an operator.
  bool _wordStart(String text, int pos) =>
      pos == 0 || ' \t\n;|&()'.contains(text[pos - 1]);

  /// The opening quote at [pos], one of [_quotes], or null.
  String? _quoteAt(String text, int pos) {
    for (final quote in _quotes) {
      if (text.startsWith(quote, pos)) return quote;
    }
    return null;
  }

  /// Offset after the quote closing a string opened with [quote] whose body
  /// starts at [pos], or -1. Backslash escapes the next character, except
  /// in '...'.
  int _quotedEnd(String text, int pos, String quote) {
    final close = quote.codeUnitAt(quote.length - 1);
    final escapes = quote != "'";
    while (pos < text.length) {
      final c = text.codeUnitAt(pos);
      if (c == close) return pos + 1;
      pos += escapes && c == 0x5C /* \ */ ? 2 : 1;
    }
    return -1;
  }

  /// Start of the line that ends a here-doc with [delimiter] (trimmed, so
  /// `<<-` delimiters may be indented), searching lines from [pos] that
  /// start before [limit], or -1.
  int _delimiterLine(String text, int pos, int limit, String delimiter) {
    while (pos < limit) {
      final lineEnd = findLineEnd(text, pos, text.length);
      if (text.substring(pos, lineEnd).trim() == delimiter) return pos;
      pos = lineEnd + 1;
    }
    return -1;
  }
}
