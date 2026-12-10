// 建业务库最小权限账号;在 admin 库认证后执行
// 用法:
//   APP_PASSWORD='...' mongosh -u admin -p '<PASSWORD>' --authenticationDatabase admin \
//     --file init-app-user.js
//
// 账号规划见第 3 篇:应用只给目标库 readWrite,不碰 admin。

const appPwd = process.env.APP_PASSWORD;
if (!appPwd) {
  throw new Error("APP_PASSWORD 未设置");
}

const app = db.getSiblingDB("app");
const exists = app.getUser("app");
if (exists) {
  app.updateUser("app", { pwd: appPwd });
  print("updated user app");
} else {
  app.createUser({
    user: "app",
    pwd: appPwd,
    roles: [{ role: "readWrite", db: "app" }],
  });
  print("created user app");
}
