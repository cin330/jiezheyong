///|
/// Populate a freshly created demo store with three sample PTA items
/// (compile-error screenshot, problem link, and C code snippet).
pub async fn seed_demo(db : Store) -> Unit {
  let picture = demo_image()
  let code =
    #|#include <stdio.h>
    #|int main(void) {
    #|    int a, b;
    #|
    #|    // 读取两个整数
    #|    scanf("%d %d", &a, &b);
    #|    printf("%d\n", a + b)
    #|    return 0;
    #|}
  ignore(db.accept(token(16), "image", picture))
  ignore(
    db.accept(
      token(16),
      "text",
      b"https://pintia.cn/problem-sets/994805342720868352",
    ),
  )
  ignore(db.accept(token(16), "code", @utf8.encode(code)))
}
