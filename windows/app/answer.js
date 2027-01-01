// Puts a diagnosis in the order a person should meet it:
// one problem first, then what else, then the small print.
// Nothing from the diagnosis is dropped. It is only put where it can be opened.
// The same as Sources/Diagnosis/Answer.swift on the Mac.
(function (root) {
'use strict'

const { LIMIT, words } = root.Rules

const SURENESS = {
  sure: "I'm sure this is slowing it down.",
  likely: 'This is probably the main reason.',
  maybe: "This could be the reason, but I'm not certain.",
}
// Without these it can't be sure that nothing else is the reason.
const MOST_IMPORTANT_CHECKS = ['Memory', 'Processor', 'Open apps']

const isProblem = finding => finding.weight >= LIMIT.problem
const isAboutSameApp = (a, b) => !!a.app && !!b.app && a.app.id === b.app.id

// One sentence for the main problem, such as "Edge is using about 3.2 GB of memory and has a lot open."
// `same` holds the other problems of the same app.
function shortReason(lead, same) {
  const all = [lead, ...same]
  const uses = all.map(f => f.app && f.app.uses).filter(Boolean)
  if (!uses.length) return lead.evidence[0] || ''
  let does = 'is using about ' + uses.join(' and ')
  if (uses.length < all.length) does += (uses.length === 1 ? ' and ' : ', and ') + 'has a lot open'
  const who = lead.title.includes(lead.app.name) ? 'It' : lead.app.who
  return `${who} ${does}.`
}

// Findings about the same app share one line that opens. Returns lists of findings.
function groupByApp(findings) {
  const groups = []
  for (const finding of findings) {
    const group = groups.find(g => isAboutSameApp(g[0], finding))
    if (group) group.push(finding)
    else groups.push([finding])
  }
  return groups
}

// One line that opens, made from a group of findings.
function topic(group) {
  const [first] = group
  const fixes = []
  for (const { fix } of group) {
    if (!fixes.some(f => f.title === fix.title)) fixes.push(fix)
  }
  const reasons = group.flatMap(f => f.evidence)
  if (first.confidence === 'maybe' && isProblem(first)) {
    reasons.push("I'm not certain this is slowing it down.")
  }
  return {
    id: first.app ? 'app:' + first.app.id : first.cause,
    title: group.length > 1 ? `${first.app.name}: ${group.length} things` : first.title,
    fixes,
    reasons,
  }
}

// The line under the reason that says how certain it is, when that matters.
function doubtOf(d) {
  const { lead, couldNotCheck: missing } = d
  if (lead && lead.confidence === 'maybe') return SURENESS.maybe
  if (lead) {
    const isBlind = missing.some(name => MOST_IMPORTANT_CHECKS.includes(name))
    return isBlind ? "I couldn't check everything, so there may be another reason." : null
  }
  if (d.verdict !== 'healthy' || !missing.length) return null
  const isOnlyHeat = missing.length === 1 && missing[0] === 'Heat'
  return isOnlyHeat ? words.noHeat : "I couldn't check everything."
}

// The first sentence, and the rest.
function splitDetail(detail) {
  const end = detail.indexOf('. ')
  return end < 0 ? [detail] : [detail.slice(0, end + 1), detail.slice(end + 2)]
}

function answer(d) {
  const { lead } = d
  // Everything about the main app belongs to the main answer, so it is never listed again below.
  const sameApp = lead ? d.others.filter(f => isAboutSameApp(f, lead)) : []
  const groups = groupByApp(d.others.filter(f => !sameApp.includes(f)))
  const [firstSentence, ...restOfDetail] = splitDetail(d.detail)

  let why = restOfDetail
  if (lead) {
    why = [...lead.evidence]
    for (const finding of sameApp) {
      why.push(...finding.evidence)
      if (finding.fix.action === 'advice') why.push(finding.fix.title)
    }
  }
  return {
    headline: d.headline,
    reason: lead ? shortReason(lead, sameApp.filter(isProblem)) : firstSentence,
    doubt: doubtOf(d),
    fix: lead ? lead.fix : null,
    more: groups.filter(group => group.some(isProblem)).map(topic),
    details: {
      why,
      sureness: lead ? SURENESS[lead.confidence] : null,
      tips: groups.filter(group => !group.some(isProblem)).map(topic),
      fine: d.checkedAndFine,
      missing: d.couldNotCheck,
    },
  }
}

root.Rules.answer = answer
})(typeof window === 'undefined' ? globalThis : window)
