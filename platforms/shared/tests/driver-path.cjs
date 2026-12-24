// SPDX-License-Identifier: MIT
"use strict";
const path=require("node:path");
const root=process.env.VEY_TEST_DIR||path.resolve(__dirname,"../../../.build/client-tests");
module.exports=name=>path.join(root,process.platform==="win32"?name+".exe":name);
