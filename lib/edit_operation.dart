import 'motion/motion.dart';
import 'operator/operator_base.dart';

/// Immutable operation: a motion with optional operator and count.
class EditOperation {
  final OperatorAction? op;
  final Motion motion;
  final int count;

  bool get linewise => motion.linewise;

  const EditOperation({this.op, required this.motion, this.count = 1});
}
