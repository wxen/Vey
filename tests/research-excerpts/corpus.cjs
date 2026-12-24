"use strict";
const assert=require("node:assert/strict");
const lengths=[4097,4500,6200,8192,16384,32768];
const languages=["en","zh","ja"];
const bytes=Buffer.byteLength;
const filler=[
  [
    "The quay remains open during the inspection. The calibration sheet uses local time. Recheck the site log against the signed draft. ",
    "Audit records describe painted lines, supervisor shifts, site maps and dates. Only verified measurements carry the required units. ",
    "No carrier uses this auxiliary platform on Sundays. The survey group revised the schedule after the previous inspection. "
  ],[
    "沿岸勘测组核对了站点示意图。有关班次、设备维护日期和交接流程的说明仍然有效，现场数据应以签字记录为准。",
    "现场记录采用当地时间，说明中把空载和满载分开。整理检查日志后，团队再次核对了受影响的码头。",
    "运输公司将于周末检查通道标线，核查过期设备标签和服务记录。辅助路线只在工作人员值班时使用。"
  ],[
    "調査員は埠頭の案内図を確認した。作業時刻は現地時間で記録し、検査時に使った資料を保管する。",
    "前回の点検では補助通路の標識を交換した。運航表と点検記録の照合が済み次第、係員が担当区間を確認する。",
    "船会社は週末の作業予定を見直した。補助設備の使用記録、運行日誌および引き継ぎ内容は別表に収めた。"
  ]
];
const captions=[
  ["Draft berth limit","Revised operating limit","Confirmed safe limit","Binding capacity for this shift"],
  ["初稿规定的泊位限额","更正后的运行限额","最终通过的限额","该班次的有效载荷上限"],
  ["当初の許容荷重","訂正後の運用上限","最終承認済み上限","この時間帯の有効積載量"]
];
const seed=0x974ce125;
function* corpus() {
  let state=seed;
  const random=limit=>{
    state^=state<<13;state^=state>>>17;state^=state<<5;
    return Math.floor((state>>>0)/4294967296*limit);
  };
  function fill(n,lang,form,dense=false) {
    if(n===0)return "";
    const line=dense?'{"係留":"éλ一\\"判定\\","荷重":"αβΩ♻️"}\n':filler[lang][random(3)];
    const unit=form===0||dense?line:'{"note":"'+line+'","bay":"B-'+(random(87)+10)+'","active":false}\n';
    const data=Buffer.from(unit.repeat(Math.ceil(n/bytes(unit))));
    let end=n-1;while(end>0&&(data[end]&192)===128)end--;
    return data.subarray(0,end).toString()+" ".repeat(n-1-end)+"\n";
  }
  let index=0;
  for(let lang=0;lang<3;lang++)for(let form=0;form<2;form++)for(const size of lengths) {
    for(const [group,number] of [["anchor",5],["random",100],["edge",10],["dense",5]])for(let k=0;k<number;k++) {
      const id=String(++index).padStart(4,"0");
      const fact=n=>{
        const label=captions[lang][n], quantity=1000+random(7000), source="[S"+(n%3+1)+"]";
        return form===0?label+" · K"+id+" = "+quantity+" kg "+source+".":JSON.stringify({id:"K"+id,limit:label,kg:quantity,ref:source});
      };
      const head=fact(0),middle=fact(1),tail=fact(2),single=fact(3);
      let marks=[];
      if(group==="anchor"||group==="dense"){
        const center=Math.floor((size-bytes(middle))/2)+random(241)-120;
        marks=[[random(115),head],[center,middle],[size-bytes(tail)-random(115),tail]];
      } else {
        const distance=1550+random(601);
        const at=group==="random"?random(size-bytes(single)+1):(k%2===0?distance:size-bytes(single)-distance);
        marks=[[at,single]];
      }
      let text="";
      function space(end) {
        let p=bytes(text);assert(p<=end);
        if(group!=="dense"){text+=fill(end-p,lang,form);return;}
        const left=Math.floor(size/2)-320,right=left+640;
        if(p<left){text+=fill(Math.min(left,end)-p,0,0);p=bytes(text);}
        if(p<right&&p<end){text+=fill(Math.min(right,end)-p,lang,form,true);p=bytes(text);}
        if(p<end)text+=fill(end-p,0,0);
      }
      for(const [pos,body] of marks){space(pos);text+=body;}
      space(size);
      assert.equal(bytes(text),size);assert(!text.includes("�"));
      yield {id,lang:languages[lang],form,size,group,text,marks};
    }
  }
}
module.exports={corpus,seed};
