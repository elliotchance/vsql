// ast_boxes.h gives V the object of an interface value (see ast_boxes.v),
// because V does not let a program read it.
#define vsql_ast_box_object(b) ((b)._object)

// vsql_ast_box_take makes the box b the owner of its object, which must be on
// the heap. V then frees the object with the box.
#define vsql_ast_box_take(b) ((b)->_object_is_boxed = true)

// vsql_swap exchanges two values of size bytes (see take).
static inline void vsql_swap(void *a, void *b, size_t size) {
  unsigned char *x = (unsigned char *)a;
  unsigned char *y = (unsigned char *)b;
  for (size_t i = 0; i < size; i++) {
    unsigned char byte = x[i];
    x[i] = y[i];
    y[i] = byte;
  }
}
