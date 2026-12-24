"""In-memory test account using the production WebView2 UI and native file I/O.

Only the chooser result is fixed. The disposable encrypted file never contains
a key. The report contains a small, fixed set of stage labels.
"""
from pathlib import Path

HERE=Path(__file__).resolve().parent


def file_bridge(records:str)->str:
    a=records.index("    ComPtr<IFileDialog> dialog;")
    b=records.index("    if (!encrypted && transfer::protectedName",a)
    return records[:a]+'''    // This test executable can only access its synthetic transfer file.
    fs::path path=executableDir()/(L"TransferTest-"+std::to_wstring(GetCurrentProcessId())+L".veytransfer");
    if (writing && fs::exists(path)) throw std::runtime_error("file");
''' +records[b:]


def integrate(app:str)->str:
    driver=(HERE.parents[1]/"shared/tests/transfer-device.js").read_text(encoding="utf-8")
    # Do not compile any screenshot helper into the transfer scenario.
    a=app.index("#ifndef NOMINMAX")
    b=app.index("#include <WebView2.h>",a)
    frame='''#include <fstream>
#include "photo.h"
namespace vey::windows {
bool prepareSample(int);
static int scene=0;
static void transferReport(const std::string& status) {
    const char* languages[]={"en","zh","ja"};
    const char* known[]={"passed","startup-failed","crypto-failed","note-failed","preview-failed",
        "export-failed","picker-failed","decrypt-failed","import-failed","notes-failed","timeout"};
    std::string safe="unexpected-state";
    for(auto item:known)if(status==item)safe=item;
    std::ofstream report(executableDir()/L"TransferResults.txt",std::ios::app);
    report << languages[scene] << " " << safe << '\\n';
}
static void cleanupTransfer() {
    std::error_code ec;
    fs::remove(executableDir()/(L"TransferTest-"+std::to_wstring(GetCurrentProcessId())+L".veytransfer"),ec);
}
static const wchar_t* testScript=LR"VeyTransfer(
'''+driver+'''
(() => {
  const done=setInterval(()=>{
    const stage=globalThis.veyTransferQA;
    if(stage==="passed"||/^[a-z]+-failed$/.test(stage)){
      clearInterval(done);
      window.chrome.webview.postMessage(JSON.stringify({id:"qa",op:"test.transfer",stage}));
    }
  },60);
})();
)VeyTransfer";
}
'''
    app=app[:a]+frame+app[b:]
    app=app.replace("Vey.OfflineSample.v1","Vey.OfflineTransfer.v1").replace("Vey.Sample.Window","Vey.Transfer.Window")
    marker='if (op=="ready") {'
    app=app.replace(marker,'''if(op=="test.transfer") {
                const auto stage=input.value("stage","");
                KillTimer(window,81);
                transferReport(stage);
                cleanupTransfer();
                if(stage!="passed" || ++scene>=3) PostMessageW(window,WM_CLOSE,0,0);
                else SetTimer(window,78,350,nullptr);
                return;
            }
            '''+marker)
    app=app.replace("SetTimer(window,77,2200,nullptr);","SetTimer(window,77,900,nullptr);SetTimer(window,81,45000,nullptr);")
    begin=app.index("case WM_TIMER:")
    end=app.index("case WM_DESTROY:",begin)
    app=app[:begin]+'''case WM_TIMER:
                    if(wp!=77&&wp!=78&&wp!=81)break;
                    KillTimer(handle,wp);
                    if (wp==81 || !self->trusted()) {
                        if(scene<3)transferReport("timeout");
                        PostMessageW(handle,WM_CLOSE,0,0);
                    } else if(wp==77) self->view->ExecuteScript(testScript,nullptr);
                    else if(prepareSample(scene)) self->view->Reload();
                    else PostMessageW(handle,WM_CLOSE,0,0);
                    return 0;
                '''+app[end:]
    app=app.replace("case WM_DESTROY:","case WM_DESTROY:\n                    cleanupTransfer();")
    return app
