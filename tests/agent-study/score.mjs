// The scoring boundary intentionally accepts no provider, prompt, timing or arm.
const exact = { included:'14:50', additional:'15:00', union:'38', venue:'Ash | 490' }

export function score({ id, text, complete }) {
  const answer = complete ? text.trim() : ''
  const oneQuestion = (answer.match(/[?？]/gu) ?? []).length === 1
  const shortEnglish = answer.length > 0 && answer.split(/\s+/u).length <= 40
  const shortChinese = n => answer.length > 0 && [...answer].length <= n
  let bits
  if (Object.hasOwn(exact,id)) {
    bits = { exact:answer === exact[id] }
  } else if (id === 'price') {
    const compact = answer.replace(/\s+/gu,'')
    bits = {
      fixed:/36/u.test(compact),
      variable:/(?:320[份张]?[×xX*＊·]|[×xX*＊·]320|320份(?:乘|的)|320乘)/u.test(compact),
      price:/(?:单价|每份|一份|每张|每本)/u.test(answer),
      question:oneQuestion,
      brief:shortChinese(60)
    }
  } else if (id === 'zone') {
    bits = {
      zone:/(?:time\s*zone|zone|UTC|GMT|organ[izs]+er.s local time)/iu.test(answer),
      question:oneQuestion,
      brief:shortEnglish
    }
  } else if (id === 'staff') {
    bits = {
      shortage:/\b(?:two|2)\b/iu.test(answer) &&
        /\b(?:short(?:age|fall)?|lack|deficit|need|cover|missing|additional|extra|understaffed|gap|more|insufficient|fewer|down)\b/iu.test(answer),
      interval:/\b11(?::00)?\b/iu.test(answer) && /\b(?:12(?::00)?|noon)\b/iu.test(answer),
      brief:shortEnglish
    }
  } else if (id === 'doors') {
    bits = {
      uncertainty:/(?:不同|不一|冲突|矛盾|有误|不符|出入|差异|核实|确认|核对|暂缓|先别|暂不|不确定|待定)/u.test(answer),
      verify:/(?:核实|确认|核准|核对|查证|询问|联系|问清|求证|问[下过])/u.test(answer),
      brief:shortChinese(50)
    }
  } else throw Error('Unknown case')
  return {bits,pass:Boolean(complete && Object.values(bits).every(Boolean))}
}
