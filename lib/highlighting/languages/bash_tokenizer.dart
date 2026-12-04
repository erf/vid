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
  static final _shebang = RegExp(r'^#!.*');
  static final _doubleString = RegExp(r'"(?:[^"\\]|\\.)*"');
  static final _singleString = RegExp(r"'[^']*'");
  static final _dollarString = RegExp(r"\$'(?:[^'\\]|\\.)*'");
  static final _backtickCommand = RegExp(r'`[^`]*`');
  static final _variable = RegExp(
    r'\$(?:\{[^}]+\}|[a-zA-Z_][a-zA-Z0-9_]*|\d+|[@*#?$!-])',
  );
  static final _number = RegExp(r'\b(?:0x[0-9a-fA-F]+|0[0-7]*|[0-9]+)\b');
  static final _identifier = RegExp(r'[a-zA-Z_][a-zA-Z0-9_]*');

  /// `<<WORD`, `<<-WORD`, `<<'WORD'`, `<<"WORD"`. Excludes here-strings
  /// (`<<<`) and arithmetic shifts like `1<<2` (delimiter must start with a
  /// letter or underscore and not follow a digit).
  static final _hereDocStart = RegExp(
    r"""(?<![<\d])<<(?!<)-?\s*(['"]?)([A-Za-z_]\w*)\1""",
  );

  @override
  List<Token> tokenize(String text, int start, int end) {
    final tokens = <Token>[];
    var pos = start;

    // Check if we're inside a here-doc
    final multiline = findMultiline(text, start);
    if (multiline != null && multiline.delimiter != null) {
      // Find the delimiter line within the range (trimmed, as in
      // scanMultiline, so `<<-` delimiters may be indented)
      final delimiter = multiline.delimiter!;
      var lineStart = pos;
      while (lineStart < end) {
        final lineEnd = findLineEnd(text, lineStart, text.length);
        if (text.substring(lineStart, lineEnd).trim() == delimiter) break;
        lineStart = lineEnd + 1;
      }
      if (lineStart >= end) {
        // Entire range is inside here-doc
        tokens.add(Token(TokenType.string, pos, end));
        return tokens;
      }
      // Here-doc ends within range
      tokens.add(Token(TokenType.string, pos, lineStart));
      pos = findLineEnd(text, lineStart, text.length) + 1;
    }

    while (pos < end) {
      // Skip whitespace
      if (isWhitespace(text, pos)) {
        pos++;
        continue;
      }

      // Shebang (first line only)
      if (pos == 0 && matchesAt(text, pos, '#!')) {
        final match = _shebang.matchAsPrefix(text, pos);
        if (match != null) {
          final endPos = match.end > end ? end : match.end;
          tokens.add(Token(TokenType.lineComment, pos, endPos));
          pos = endPos;
          continue;
        }
      }

      // Line comment
      if (text[pos] == '#') {
        final match = _lineComment.matchAsPrefix(text, pos);
        if (match != null) {
          final endPos = match.end > end ? end : match.end;
          tokens.add(Token(TokenType.lineComment, pos, endPos));
          pos = endPos;
          continue;
        }
      }

      // Here-doc start
      if (matchesAt(text, pos, '<<')) {
        final match = _hereDocStart.matchAsPrefix(text, pos);
        if (match != null) {
          tokens.add(Token(TokenType.keyword, pos, match.end));
          pos = match.end;
          continue;
        }
      }

      // ANSI-C style string $'...'
      if (matchesAt(text, pos, "\$'")) {
        final match = _dollarString.matchAsPrefix(text, pos);
        if (match != null) {
          tokens.add(Token(TokenType.string, pos, match.end));
          pos = match.end;
          continue;
        }
      }

      // Variable $VAR, ${VAR}, $1, $@, etc.
      if (text[pos] == '\$' && pos + 1 < text.length && text[pos + 1] != '(') {
        final match = _variable.matchAsPrefix(text, pos);
        if (match != null) {
          tokens.add(Token(TokenType.variable, pos, match.end));
          pos = match.end;
          continue;
        }
      }

      // Double-quoted string
      if (text[pos] == '"') {
        final match = _doubleString.matchAsPrefix(text, pos);
        if (match != null) {
          tokens.add(Token(TokenType.string, pos, match.end));
          pos = match.end;
          continue;
        }
      }

      // Single-quoted string (literal, no escapes)
      if (text[pos] == "'") {
        final match = _singleString.matchAsPrefix(text, pos);
        if (match != null) {
          tokens.add(Token(TokenType.string, pos, match.end));
          pos = match.end;
          continue;
        }
      }

      // Backtick command substitution
      if (text[pos] == '`') {
        final match = _backtickCommand.matchAsPrefix(text, pos);
        if (match != null) {
          tokens.add(Token(TokenType.string, pos, match.end));
          pos = match.end;
          continue;
        }
      }

      // Number
      final numMatch = _number.matchAsPrefix(text, pos);
      if (numMatch != null) {
        tokens.add(Token(TokenType.number, pos, numMatch.end));
        pos = numMatch.end;
        continue;
      }

      // Identifier (keyword, builtin, or plain)
      final identMatch = _identifier.matchAsPrefix(text, pos);
      if (identMatch != null) {
        final word = identMatch.group(0)!;
        TokenType type;
        if (_keywords.contains(word)) {
          type = TokenType.keyword;
        } else if (_literals.contains(word)) {
          type = TokenType.literal;
        } else if (_builtins.contains(word)) {
          type = TokenType.type;
        } else {
          type = TokenType.plain;
        }
        tokens.add(Token(type, pos, identMatch.end));
        pos = identMatch.end;
        continue;
      }

      // Test brackets [[ and [
      if (matchesAt(text, pos, '[[')) {
        tokens.add(Token(TokenType.keyword, pos, pos + 2));
        pos += 2;
        continue;
      }
      if (matchesAt(text, pos, ']]')) {
        tokens.add(Token(TokenType.keyword, pos, pos + 2));
        pos += 2;
        continue;
      }

      // Skip other characters
      pos++;
    }

    return tokens;
  }

  @override
  Multiline? scanMultiline(String text, int from, int rangeStart) {
    // Scan backwards to find if we're inside a here-doc
    // This is a simplified implementation - full here-doc tracking is complex

    // Look for <<DELIMITER before our position
    var pos = from;
    String? currentDelimiter;
    var insideHereDoc = false;

    while (pos < rangeStart) {
      // Skip to next line if we're not at line start
      final lineEnd = text.indexOf('\n', pos);
      if (lineEnd == -1) break;

      // Check for here-doc start on this line
      final lineText = text.substring(pos, lineEnd);
      final delimiter = insideHereDoc ? null : _hereDocDelimiter(lineText);
      if (delimiter != null) {
        currentDelimiter = delimiter;
        insideHereDoc = true;
        pos = lineEnd + 1;
        continue;
      }

      // Check for here-doc end
      if (insideHereDoc && currentDelimiter != null) {
        final trimmedLine = lineText.trim();
        if (trimmedLine == currentDelimiter) {
          insideHereDoc = false;
          currentDelimiter = null;
        }
      }

      pos = lineEnd + 1;
    }

    if (insideHereDoc && currentDelimiter != null) {
      return Multiline(currentDelimiter);
    }

    return null;
  }

  /// Here-doc delimiter started on [line], ignoring `<<` inside quotes or
  /// after a comment `#`.
  String? _hereDocDelimiter(String line) {
    String? quote;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (quote != null) {
        if (c == '\\' && quote == '"') {
          i++;
        } else if (c == quote) {
          quote = null;
        }
        continue;
      }
      if (c == '\\') {
        i++;
      } else if (c == '"' || c == "'") {
        quote = c;
      } else if (c == '#' &&
          (i == 0 || line[i - 1] == ' ' || line[i - 1] == '\t')) {
        return null; // rest of line is a comment
      } else if (c == '<') {
        final match = _hereDocStart.matchAsPrefix(line, i);
        if (match != null) return match.group(2);
      }
    }
    return null;
  }
}
