" almanote の見た目。隠す所（リンクの飛び先・目印）と色
if exists('b:current_syntax') | finish | endif
syntax case match
syntax cluster almaIn contains=almaLink,almaAnchor,almaItem,almaBold,almaCode,almaName
syntax match almaBold /\*\*[^*]\+\*\*/
syntax match almaCode /`[^`]\+`/
syntax match almaH1 /^#\%(\s.*\)\?$/ contains=@almaIn
syntax match almaH2 /^##\%(\s.*\)\?$/ contains=@almaIn
syntax match almaH3 /^#\{3,6}\%(\s.*\)\?$/ contains=@almaIn
syntax match almaRule /^\s*\%(---\+\|\*\*\*\+\)\s*$/
syntax match almaQuote /^\s*>.*$/ contains=@almaIn
syntax match almaB1 /^\s\?[-*]\ze /
syntax match almaB2 /^\s\{2,3}[-*]\ze /
syntax match almaB3 /^\s\{4,5}[-*]\ze /
syntax match almaB4 /^\s\{6,}[-*]\ze /
syntax region almaLink matchgroup=almaHide start=/\[\ze[^\]]*\]([^)]*)/ end=/\]([^)]*)/ oneline concealends
syntax match almaItem /\%(^\s*- \)\@<=\[\d\+\](#\d\+) \?/ conceal
syntax match almaToc /\%(^\s*- \[\(\d\+\)\](#\1) \)\@80<=.\+$/ contains=@almaIn
syntax match almaAnchor /<a id="r\?\d\+"><\/a>/ conceal
syntax match almaImage /^\s*!\[[^\]]*\]([^)]\+)\s*$/ conceal
if get(g:, 'almanote_lang', 'ja') !=# 'ja'
  " 決まった言葉は隠して、今の言葉を横に出す
  syntax match almaHead /\%(^# \)\@<=\%(目次\|ジャーナル\|本文\)$/ conceal contained containedin=almaH1
  syntax match almaName /\[\%(第\d週（[^）]*）\|\d\{1,2}月\|\d\{4}年\)\]([0-9w-]\+\.md)/ conceal
  if exists('b:almanote_title')
    execute 'syntax match almaTitle /\%(^# \)\@<=' . escape(b:almanote_title, '/\.*[]^$~') . '/ conceal contained containedin=almaH1'
  endif
endif
syntax region almaYaml start=/\%^---$/ end=/^---$/
highlight default link almaBold AlmanoteBold
highlight default link almaCode AlmanoteCode
highlight default link almaH1 AlmanoteH1
highlight default link almaH2 AlmanoteH2
highlight default link almaH3 AlmanoteH3
highlight default link almaRule AlmanoteRule
highlight default link almaQuote AlmanoteQuote
highlight default link almaB1 AlmanoteB1
highlight default link almaB2 AlmanoteB2
highlight default link almaB3 AlmanoteB3
highlight default link almaB4 AlmanoteB4
highlight default link almaLink AlmanoteLink
highlight default link almaToc AlmanoteLink
highlight default link almaYaml AlmanoteDim
let b:current_syntax = 'almanote'
