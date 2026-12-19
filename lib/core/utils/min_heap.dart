/// A binary min-heap backed by a list.
///
/// Useful when only the smallest element is needed at each step, or when a
/// list has to be returned in ascending order without sorting it on a server.
class MinHeap<T> {
  final List<T> _items;
  final Comparator<T> compare;

  /// Creates an empty min-heap using [compare].
  MinHeap({required this.compare}) : _items = <T>[];

  /// Builds a min-heap from [items] in O(n) time (Floyd's heapify).
  MinHeap.fromIterable(Iterable<T> items, {required this.compare})
      : _items = List<T>.of(items) {
    for (var i = _items.length ~/ 2 - 1; i >= 0; i--) {
      _siftDown(i);
    }
  }

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;

  /// Returns the smallest element without removing it.
  T get peek => _items.first;

  /// Adds [value] to the heap in O(log n) time.
  void push(T value) {
    _items.add(value);
    _siftUp(_items.length - 1);
  }

  /// Removes and returns the smallest element in O(log n) time.
  T pop() {
    final smallest = _items.first;
    final last = _items.removeLast();
    if (_items.isNotEmpty) {
      _items[0] = last;
      _siftDown(0);
    }
    return smallest;
  }

  /// Removes all elements and returns them in ascending order.
  List<T> toSortedList() {
    final result = <T>[];
    while (_items.isNotEmpty) {
      result.add(pop());
    }
    return result;
  }

  void _siftUp(int index) {
    while (index > 0) {
      final parent = (index - 1) ~/ 2;
      if (compare(_items[index], _items[parent]) >= 0) break;
      _swap(index, parent);
      index = parent;
    }
  }

  void _siftDown(int index) {
    final length = _items.length;
    while (true) {
      final left = index * 2 + 1;
      final right = left + 1;
      var smallest = index;

      if (left < length && compare(_items[left], _items[smallest]) < 0) {
        smallest = left;
      }
      if (right < length && compare(_items[right], _items[smallest]) < 0) {
        smallest = right;
      }
      if (smallest == index) break;

      _swap(index, smallest);
      index = smallest;
    }
  }

  void _swap(int a, int b) {
    final temp = _items[a];
    _items[a] = _items[b];
    _items[b] = temp;
  }
}
