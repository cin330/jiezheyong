///|
/// 仅首次启动独立演示库时写入三条示例。
async fn seed_demo(db : Store) -> Unit {
  let picture = @fs.read_binary("examples/compile.png")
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
