import 'edit_operation.dart';
import 'motion/motion.dart';
import 'operator/operator_base.dart';

/// Accumulates input to build an EditOperation.
///
/// Used during input parsing to collect operator, motion and count before
/// building an immutable [EditOperation].
class EditBuilder {
  OperatorAction? op;
  Motion? motion;
  int? count;

  void reset() {
    op = null;
    motion = null;
    count = null;
  }

  /// Build an immutable EditOperation from accumulated state.
  EditOperation build() {
    return EditOperation(op: op, motion: motion!, count: count ?? 1);
  }
}
