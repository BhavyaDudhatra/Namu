/// Tiny arithmetic engine for the in-form calculator.
///
/// Evaluates expressions in major currency units (rupees/dollars/…) with
/// + − × ÷, parentheses, unary signs and postfix %. Callers convert the
/// result to minor units (paise/cents) with integer arithmetic, so stored
/// amounts stay exact. Throws [FormatException] on invalid input.
class CalculatorService {
  CalculatorService._();

  static double evaluate(String expression) {
    final tokens = _tokenize(expression);
    if (tokens.isEmpty) throw const FormatException('Empty expression.');
    final parser = _Parser(tokens);
    final value = parser.parseExpression();
    if (parser.hasMore) {
      throw const FormatException('Unexpected trailing characters.');
    }
    if (!value.isFinite) {
      throw const FormatException('Result is out of range.');
    }
    return value;
  }

  static List<_Token> _tokenize(String input) {
    final tokens = <_Token>[];
    var i = 0;
    while (i < input.length) {
      final char = input[i];
      if (char == ' ' || char == '\t') {
        i++;
        continue;
      }
      if ('+-*/%\u00d7\u00f7\u2212()'.contains(char)) {
        tokens.add(_Token(char, null));
        i++;
        continue;
      }
      if (_isDigit(char) || char == '.') {
        final start = i;
        var seenDot = false;
        while (i < input.length && (_isDigit(input[i]) || input[i] == '.')) {
          if (input[i] == '.') {
            if (seenDot) {
              throw const FormatException('Invalid number.');
            }
            seenDot = true;
          }
          i++;
        }
        final text = input.substring(start, i);
        final value = double.tryParse(text);
        if (value == null) throw FormatException('Invalid number "$text".');
        tokens.add(_Token('n', value));
        continue;
      }
      throw FormatException('Unexpected character "$char".');
    }
    return tokens;
  }

  static bool _isDigit(String char) {
    final code = char.codeUnitAt(0);
    return code >= 48 && code <= 57;
  }
}

class _Token {
  const _Token(this.kind, this.value);
  final String kind;
  final double? value;
}

class _Parser {
  _Parser(this.tokens);
  final List<_Token> tokens;
  int _pos = 0;

  bool get hasMore => _pos < tokens.length;

  _Token? get _peek => hasMore ? tokens[_pos] : null;

  double parseExpression() {
    var value = _parseTerm();
    while (_peek?.kind == '+' ||
        _peek?.kind == '-' ||
        _peek?.kind == '\u2212') {
      final op = tokens[_pos++].kind;
      final rhs = _parseTerm();
      value = (op == '+') ? value + rhs : value - rhs;
    }
    return value;
  }

  double _parseTerm() {
    var value = _parseFactor();
    while (_peek?.kind == '*' ||
        _peek?.kind == '×' ||
        _peek?.kind == '/' ||
        _peek?.kind == '÷') {
      final op = tokens[_pos++].kind;
      final rhs = _parseFactor();
      if ((op == '/' || op == '÷')) {
        if (rhs == 0) {
          throw const FormatException('Cannot divide by zero.');
        }
        value = value / rhs;
      } else {
        value = value * rhs;
      }
    }
    return value;
  }

  double _parseFactor() {
    final token = _peek;
    if (token == null) throw const FormatException('Unexpected end.');
    if (token.kind == '+' || token.kind == '-') {
      _pos++;
      final inner = _parseFactor();
      return token.kind == '-' ? -inner : inner;
    }
    if (token.kind == '(') {
      _pos++;
      final inner = parseExpression();
      if (_peek?.kind != ')') {
        throw const FormatException('Missing closing parenthesis.');
      }
      _pos++;
      return _applyPercent(inner);
    }
    if (token.kind == 'n') {
      _pos++;
      return _applyPercent(token.value!);
    }
    throw FormatException('Unexpected "${token.kind}".');
  }

  double _applyPercent(double value) {
    if (_peek?.kind == '%') {
      _pos++;
      return value / 100;
    }
    return value;
  }
}
