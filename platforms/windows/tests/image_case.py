"""Compile a fixed offline image scenario into a temporary integration host."""
from pathlib import Path
HERE=Path(__file__).resolve().parent


def integrate(app: str) -> str:
    driver=(HERE/"image_sample.js").read_text(encoding="utf-8")
    app=app.replace('L"VeySample.exe"','L"VeyPictures.exe"')
    app=app.replace("bool prepareSample(int);",'''bool prepareSample(int);
fs::path samplePicture();
bool sampleCount(int);
void sampleReport(const char*);
void sampleCleanup();
static const wchar_t* driver=LR"VeyTest('''+driver+''')VeyTest";''')
    marker='if (op=="ready") {'
    app=app.replace(marker,'''if(op=="sample.check") {
                auto stage=input.value("step","");
                if(stage=="consent" && sampleCount(0)) SetTimer(window,78,500,nullptr);
                else if(stage=="image" && sampleCount(1)) SetTimer(window,79,600,nullptr);
                else if(stage=="done" && sampleCount(5)) SetTimer(window,80,300,nullptr);
                else {
                    sampleReport(stage=="preview-failed"?"preview-error":
                        stage=="image-failed"?"payload-error":
                        stage=="appearance-failed"?"icon-error":
                        stage=="history-failed"?"history-error":"scenario-error");
                    PostMessageW(window,WM_CLOSE,0,0);
                }
                return;
            }
            '''+marker)
    app=app.replace('op=="image"?selectPhoto(window)','op=="image"?samplePicture()')
    app=app.replace("SetTimer(window,77,2200,nullptr);","SetTimer(window,77,900,nullptr);SetTimer(window,81,30000,nullptr);")
    begin=app.index("case WM_TIMER:")
    end=app.index("case WM_DESTROY:",begin)
    app=app[:begin]+'''case WM_TIMER:
                    if(wp<77||wp>81) break;
                    KillTimer(handle,wp);
                    if(wp==81 || !self->trusted()) {
                        sampleReport("timeout");
                        PostMessageW(handle,WM_CLOSE,0,0);
                    } else if(wp==77) self->view->ExecuteScript(driver,nullptr);
                    else if(wp==78 || wp==79) {
                        if(!snapshot()) {
                            sampleReport("capture-error");
                            PostMessageW(handle,WM_CLOSE,0,0);
                        } else self->view->ExecuteScript(wp==78?L"window.sampleContinue=1":L"window.sampleContinue=2",nullptr);
                    } else {
                        KillTimer(handle,81);
                        sampleReport("passed");
                        if (++scene>=3 || !prepareSample(scene)) PostMessageW(handle,WM_CLOSE,0,0);
                        else self->view->Reload();
                    }
                    return 0;
                '''+app[end:]
    app=app.replace("case WM_DESTROY:","case WM_DESTROY:\\n                    sampleCleanup();".replace("\\n","\n"))
    return app
