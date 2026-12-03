import 'motion/motion.dart';
import 'operator/operator_base.dart';

/// Immutable operation: a motion with optional operator, count and find
/// string.
class EditOperation {
  final OperatorAction? op;
  final Motion motion;
  final int count;
  final String? findStr;

  bool get linewise => motion.linewise;

  const EditOperation({
    this.op,
    required this.motion,
    this.count = 1,
    this.findStr,
  });
}
