import 'package:flutter_test/flutter_test.dart';

import 'package:aroundu/core/utils/min_heap.dart';

void main() {
  group('MinHeap', () {
    int compareInts(int a, int b) => a.compareTo(b);

    test('returns values in ascending order', () {
      final heap = MinHeap<int>.fromIterable(
        [42, 7, 19, 3, 88, 3, 1, 55],
        compare: compareInts,
      );

      expect(heap.toSortedList(), [1, 3, 3, 7, 19, 42, 55, 88]);
    });

    test('push and pop keep the smallest value at the top', () {
      final heap = MinHeap<int>.fromIterable([5, 9, 2], compare: compareInts);
      heap.push(1);
      heap.push(7);

      expect(heap.peek, 1);
      expect(heap.pop(), 1);
      expect(heap.pop(), 2);
      expect(heap.pop(), 5);
      expect(heap.pop(), 7);
      expect(heap.pop(), 9);
      expect(heap.isEmpty, isTrue);
    });

    test('sorts distances nearest-first', () {
      final heap = MinHeap<double>.fromIterable(
        [900.5, 12.0, 350.25, 12.0, 4999.0],
        compare: (a, b) => a.compareTo(b),
      );

      expect(heap.toSortedList(), [12.0, 12.0, 350.25, 900.5, 4999.0]);
    });
  });
}
