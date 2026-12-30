-- 画面の言葉（日本語・英語・ロシア語）。元の日本語を鍵にして引く。訳が無ければ日本語のまま出す。
-- ノートの中身（# 目次 や 第4週 など）はどの言葉でも同じで、画面に出す時だけ訳す
local dates = require('almanote.dates')
local M = { code = 'ja' }

M.NAMES = { ja = '日本語', en = 'English', ru = 'Русский' }

--- 日本語 → { 英語, ロシア語 }
M.TEXT = {
  -- AI とつなぐ
  ['コピーしたら、この画面に貼り付けてください（Ctrl+Shift+V）。'] = { 'After copying, paste it into this screen (Ctrl+Shift+V).', 'После копирования вставьте его на этот экран (Ctrl+Shift+V).' },
  ['入口ができました。下の URL をコピーしてください。'] = { 'The connection is ready. Copy the URL below.', 'Соединение готово. Скопируйте URL ниже.' },
  ['これで一通りです。Enter で練習を終えます。'] = { 'That covers the basics. Press Enter to end the practice.', 'Это основы. Нажмите Enter, чтобы завершить практику.' },
  ['AI とつなぐ'] = { 'Connect an AI', 'Подключить ИИ' },
  ['スマホやブラウザの AI（Claude など）に話すと、その言葉が今日のジャーナルに入るようになります。'] = { 'Talk to an AI on your phone or in the browser (such as Claude), and your words go into today\'s journal.', 'Говорите с ИИ в телефоне или браузере (например, Claude) — и ваши слова попадут в сегодняшний журнал.' },
  ['・AI にできるのは、読む・入れる・自分が入れた言葉を直す・画像を付けるだけです。設定（g T）で1つずつ止められます。'] = { '- The AI can only read, add, correct what it added, and attach images. You can turn each off in the settings (g T).', '- ИИ может только читать, добавлять, исправлять добавленное им и прикреплять изображения. Каждое отключается в настройках (g T).' },
  ['・almanote を開いている間だけつながります。'] = { '- The connection works only while almanote is open.', '- Связь работает, только пока almanote открыт.' },
  ['・入口には、無料の ngrok を使います。メールか Google などのアカウントで登録します。'] = { '- It uses ngrok, a free service. You sign up with e-mail or an account such as Google.', '- Используется бесплатный сервис ngrok. Регистрация по почте или через аккаунт, например Google.' },
  ['5分くらいで終わります。'] = { 'It takes about 5 minutes.', 'Это займёт около 5 минут.' },
  ['Enter 始める   Esc あとで（設定 g T からできます）'] = { 'Enter start   Esc later (from the settings, g T)', 'Enter — начать   Esc — позже (в настройках, g T)' },
  ['ngrok を almanote の中に入れます（約10MB）。ほかの所は変えません。'] = { 'Installing ngrok inside almanote (about 10 MB). Nothing else on your computer changes.', 'ngrok устанавливается внутрь almanote (около 10 МБ). Больше ничего на компьютере не меняется.' },
  ['入れています…'] = { 'Installing...', 'Установка…' },
  ['Esc やめる'] = { 'Esc cancel', 'Esc — отмена' },
  ['Enter もう一度   Esc やめる'] = { 'Enter try again   Esc cancel', 'Enter — ещё раз   Esc — отмена' },
  ['ブラウザで ngrok のページを開きました。'] = { 'The ngrok page has opened in your browser.', 'В браузере открылась страница ngrok.' },
  ['1. 無料で登録する（登録してあれば、ログイン）'] = { '1. Sign up for free (or log in if you have an account)', '1. Зарегистрируйтесь бесплатно (или войдите, если уже есть аккаунт)' },
  ['2.「Your Authtoken」のページで、Copy を押す'] = { '2. On the "Your Authtoken" page, press Copy', '2. На странице «Your Authtoken» нажмите Copy' },
  ['コピーすると、自動で次へ進みます。'] = { 'Once you copy it, this moves on by itself.', 'После копирования всё продолжится само.' },
  ['ページが開かない時: '] = { 'If the page did not open: ', 'Если страница не открылась: ' },
  ['この鍵はパスワードと同じです。人に見せないでください。'] = { 'This token is like a password. Do not show it to anyone.', 'Этот ключ — как пароль. Никому его не показывайте.' },
  ['Enter 自分で貼る   o ページをもう一度開く   Esc やめる'] = { 'Enter paste it yourself   o open the page again   Esc cancel', 'Enter — вставить самому   o — открыть страницу снова   Esc — отмена' },
  ['ngrok の鍵ではないようです。「Your Authtoken」の長い文字をコピーしてください。'] = { 'That does not look like an ngrok token. Copy the long text on the "Your Authtoken" page.', 'Это не похоже на ключ ngrok. Скопируйте длинную строку со страницы «Your Authtoken».' },
  ['入口を開いています…'] = { 'Opening the connection...', 'Открываю соединение…' },
  ['Enter もう一度   n ngrok の鍵を入れ直す   Esc やめる'] = { 'Enter try again   n enter the ngrok token again   Esc cancel', 'Enter — ещё раз   n — ввести ключ ngrok заново   Esc — отмена' },
  ['動かせませんでした。'] = { 'Could not start.', 'Не удалось запустить.' },
  ['Tailscale の許可が要ります。開いたページで許可してください: '] = { 'Tailscale needs your permission. Allow it on the page that opened: ', 'Нужно разрешение Tailscale. Разрешите на открывшейся странице: ' },
  ['入口ができました。URL はもうコピーしてあります。'] = { 'The connection is ready. The URL is already copied.', 'Соединение готово. URL уже скопирован.' },
  ['Claude の場合（無料でも、1つまで足せます）'] = { 'For Claude (one connector is allowed even on the free plan)', 'Для Claude (один коннектор можно добавить и бесплатно)' },
  ['1. 開いたページで、カスタムコネクタの追加（＋）を選ぶ'] = { '1. On the page that opened, choose to add a custom connector (+)', '1. На открывшейся странице выберите добавление своего коннектора (+)' },
  ['2. 名前に almanote、URL の欄に貼り付け'] = { '2. Enter almanote as the name and paste into the URL field', '2. Введите имя almanote и вставьте адрес в поле URL' },
  ['3. 追加を押す。認証を聞かれたら「なし」'] = { '3. Press Add. If asked about authentication, choose none', '3. Нажмите «Добавить». Если спросят об аутентификации — выберите «нет»' },
  ['一度足せば、スマホの Claude でも使えます。'] = { 'Once added, it also works in Claude on your phone.', 'После добавления работает и в Claude на телефоне.' },
  ['ChatGPT は、設定で開発者モードを使える時に、アプリとして同じ URL を足します。'] = { 'In ChatGPT, if developer mode is available in your settings, add the same URL as an app.', 'В ChatGPT, если в настройках доступен режим разработчика, добавьте тот же URL как приложение.' },
  ['URL には鍵が入っています。人に見せないでください。'] = { 'The URL contains your key. Do not show it to anyone.', 'В URL содержится ключ. Никому его не показывайте.' },
  ['AI からの連絡を待っています…'] = { 'Waiting for the AI to connect...', 'Жду подключения ИИ…' },
  ['o ページをもう一度開く   y URL をコピーし直す   Esc あとで'] = { 'o open the page again   y copy the URL again   Esc later', 'o — открыть страницу снова   y — скопировать URL снова   Esc — позже' },
  ['コピーしました。'] = { 'Copied.', 'Скопировано.' },
  ['つながりました！'] = { 'Connected!', 'Подключено!' },
  ['AI が、今日のジャーナルに入れました！'] = { 'The AI added it to today\'s journal!', 'ИИ добавил запись в сегодняшний журнал!' },
  ['これからは almanote を開いている間、いつでも話しかけられます。'] = { 'From now on, you can talk to it whenever almanote is open.', 'Теперь можно обращаться к нему, пока открыт almanote.' },
  ['試しに、AI の新しいチャットで、こう言ってみてください。'] = { 'Try saying this in a new chat with the AI:', 'Попробуйте сказать это в новом чате с ИИ:' },
  ['「almanote のジャーナルに、テスト と入れて」'] = { '"Add the word test to my almanote journal"', '«Добавь слово тест в мой журнал almanote»' },
  ['AI が使ってよいか聞いてきたら、許可してください。'] = { 'If the AI asks for permission, allow it.', 'Если ИИ спросит разрешение, разрешите.' },
  ['入らない時は、チャットの ＋ のメニューで almanote がオンになっているか見てください。'] = { 'If nothing happens, check that almanote is turned on in the chat\'s + menu.', 'Если ничего не происходит, проверьте, что almanote включён в меню + чата.' },
  ['Enter ジャーナルに戻る'] = { 'Enter back to the journal', 'Enter — вернуться к журналу' },
  ['もう別の almanote がつないでいます。そちらを閉じてから、もう一度試してください。'] = { 'Another almanote is already connected. Close it and try again.', 'Уже подключён другой almanote. Закройте его и попробуйте снова.' },
  ['鍵（authtoken）が違うようです。もう一度コピーしてください。'] = { 'The token does not seem right. Please copy it again.', 'Похоже, ключ неверный. Скопируйте его ещё раз.' },
  ['同じ ngrok の入口が、ほかで動いています（別のパソコンや ylog など）。そちらを閉じてから、もう一度試してください。'] = { 'The same ngrok address is in use elsewhere (another computer, ylog, etc.). Close it and try again.', 'Тот же адрес ngrok уже используется (на другом компьютере, в ylog и т. п.). Закройте его и попробуйте снова.' },
  ['ngrok から届いたメールで、確認を済ませてください。'] = { 'Please confirm your address using the e-mail from ngrok.', 'Подтвердите адрес в письме от ngrok.' },
  ['ネットにつながっていないようです。'] = { 'You seem to be offline.', 'Похоже, нет подключения к интернету.' },
  ['つながりませんでした: '] = { 'Could not connect: ', 'Не удалось подключиться: ' },
  ['スマホやブラウザの AI とつなぎますか？（5分くらい）'] = { 'Connect an AI on your phone or browser? (about 5 minutes)', 'Подключить ИИ в телефоне или браузере? (около 5 минут)' },
  ['AI に話した言葉が、そのまま今日のジャーナルに入るようになります。'] = { 'What you say to the AI goes straight into today\'s journal.', 'То, что вы скажете ИИ, попадёт прямо в сегодняшний журнал.' },
  ['つながなくても、almanote は全部使えます。あとからでも、設定（g T）でできます。'] = { 'almanote works fully without it. You can also do this later in the settings (g T).', 'almanote полностью работает и без этого. Это можно сделать позже в настройках (g T).' },
  ['つなぐ'] = { 'Connect', 'Подключить' },
  ['あとで'] = { 'Later', 'Позже' },
  ['つながっています'] = { 'connected', 'подключено' },
  ['Enter で、スマホやブラウザの AI（Claude など）とつなぐ。初めてなら、用意から案内します'] = { 'Press Enter to connect an AI on your phone or browser (such as Claude). Guides you from the start', 'Enter — подключить ИИ в телефоне или браузере (например, Claude). С подсказками с самого начала' },
  ['開いている間つないでおく'] = { 'Stay connected while open', 'Держать связь, пока открыт' },
  ['almanote を開くだけで、外の AI から使えるようにする'] = { 'Just opening almanote makes it available to your AI', 'Достаточно открыть almanote, чтобы ИИ мог им пользоваться' },
  ['AI との接続が切れました。g T の「AI とつなぐ」から、つなぎ直せます。'] = { 'The AI connection was lost. Reconnect from g T, "Connect an AI".', 'Связь с ИИ прервалась. Подключить снова: g T, «Подключить ИИ».' },
  ['先に、almanote を開いて g T の「AI とつなぐ」で用意してください。'] = { 'First, open almanote and set it up from g T, "Connect an AI".', 'Сначала откройте almanote и настройте в g T, «Подключить ИИ».' },
  ['ngrok をダウンロードできませんでした。ネットにつながっているか確かめてください。'] = { 'Could not download ngrok. Check your internet connection.', 'Не удалось скачать ngrok. Проверьте подключение к интернету.' },
  ['ngrok が見つかりません。Windows のセキュリティに消されたかもしれません。保護の履歴で許可してから、もう一度試してください。'] = { 'ngrok is missing. Windows Security may have removed it. Allow it under Protection history and try again.', 'ngrok не найден. Возможно, его удалила «Безопасность Windows». Разрешите его в журнале защиты и попробуйте снова.' },
  -- 初めての起動と練習
  ['Mac では、Tailscale のアプリを入れてください: https://tailscale.com/download'] = { 'On a Mac, please install the Tailscale app: https://tailscale.com/download', 'На Mac установите приложение Tailscale: https://tailscale.com/download' },
  ['練習'] = { 'Practice', 'Практика' },
  ['使い方'] = { 'How to use', 'Как пользоваться' },
  ['Enter で、練習用のノートを使って一通りやってみる（5分くらい）'] = { 'Press Enter to walk through everything in a practice notebook (about 5 minutes)', 'Enter — пройти всё по шагам в учебном блокноте (около 5 минут)' },
  ['練習を終えてから変えてください'] = { 'Finish the practice first', 'Сначала завершите практику' },
  ['使い方を練習しますか？（5分くらい）'] = { 'Would you like to practice first? (about 5 minutes)', 'Хотите сначала потренироваться? (около 5 минут)' },
  ['練習用のノートを使うので、自分のノートは汚れません。'] = { 'It uses a separate practice notebook, so your own notes stay untouched.', 'Используется отдельный учебный блокнот — ваши записи не затрагиваются.' },
  ['あとからでも、設定（g T）か almanote --tutorial でできます。'] = { 'You can also do it later from the settings (g T) or with almanote --tutorial.', 'Это можно сделать и позже: в настройках (g T) или командой almanote --tutorial.' },
  ['練習する'] = { 'Practice', 'Потренироваться' },
  ['すぐに書き始める'] = { 'Start writing now', 'Сразу начать писать' },
  ['↑↓ で選んで Enter'] = { 'Choose with ↑↓, then press Enter', 'Выберите ↑↓ и нажмите Enter' },
  ['書くモード'] = { 'WRITING mode', 'режим ПИСЬМА' },
  ['操作モード'] = { 'COMMAND mode', 'режим КОМАНД' },
  ['今: '] = { 'Now: ', 'Сейчас: ' },
  ['Ctrl+C でやめる'] = { 'Ctrl+C to quit', 'Ctrl+C — выйти' },
  ['今は書くモードです。先に Esc を押してください。'] = { 'You are in WRITING mode. Press Esc first.', 'Сейчас режим ПИСЬМА. Сначала нажмите Esc.' },
  ['ここは練習用のノートです。何でもいいので、2行ほど書いてください。'] = { 'This is a practice notebook. Write about two lines, anything you like.', 'Это учебный блокнот. Напишите пару строк — что угодно.' },
  ['保存は自動です。'] = { 'Saving is automatic.', 'Сохраняется само.' },
  ['書き終えたら Esc を押します。'] = { 'When you are done, press Esc.', 'Когда закончите, нажмите Esc.' },
  ['「書くモード」から「操作モード」に変わります。g で始まる操作は、操作モードの時だけ効きます。'] = { 'This takes you from WRITING mode to COMMAND mode. Keys starting with g only work in COMMAND mode.', 'Режим ПИСЬМА сменится режимом КОМАНД. Команды на g работают только в режиме КОМАНД.' },
  ['もう一度書くには i を押します。'] = { 'To write again, press i.', 'Чтобы снова писать, нажмите i.' },
  ['迷ったら Esc で操作モード、i で書くモードです。'] = { 'If unsure: Esc for COMMAND mode, i for WRITING mode.', 'Если запутались: Esc — режим КОМАНД, i — режим ПИСЬМА.' },
  ['Esc を押してから、g m と続けて押します。'] = { 'Press Esc, then g and m, one after the other.', 'Нажмите Esc, затем подряд g и m.' },
  ['目次を書く画面が開きます。'] = { 'This opens the screen for writing the contents.', 'Откроется экран для оглавления.' },
  ['左が今書いたもの、右が目次です。左を読んで、右に短く一言でまとめてください。'] = { 'Left: what you just wrote. Right: the contents. Read the left and sum it up in a few words on the right.', 'Слева — то, что вы написали, справа — оглавление. Прочтите левую часть и коротко подытожьте справа.' },
  ['長く書いた日は、Tab で左が続きへ進みます。'] = { 'On long days, Tab moves the left side forward.', 'Если записей много, Tab листает левую часть дальше.' },
  ['書けたら Ctrl+Q で、この画面を終えます。'] = { 'When done, press Ctrl+Q to leave this screen.', 'Когда закончите, нажмите Ctrl+Q, чтобы выйти с этого экрана.' },
  ['（Ctrl を押しながら Q）'] = { '(Hold Ctrl and press Q)', '(Удерживая Ctrl, нажмите Q)' },
  ['今度は g u で、一つ上の「週」へ上がります。'] = { 'Now press g u to go up one level, to the week.', 'Теперь нажмите g u, чтобы подняться на уровень выше — к неделе.' },
  ['日 → 週 → 月 → 年 と、上へ行くほど短くなります。'] = { 'Day → week → month → year: the higher you go, the shorter it gets.', 'День → неделя → месяц → год: чем выше, тем короче.' },
  ['ここでも g m です。左にその日を見ながら、右にその日の結論を1行書いてください。'] = { 'Press g m here too. Looking at the day on the left, write its conclusion in one line on the right.', 'Здесь тоже g m. Глядя на день слева, напишите справа его вывод одной строкой.' },
  ['月も年も、同じやり方です。'] = { 'Months and years work the same way.', 'С месяцами и годами — так же.' },
  ['Ctrl+Q で終えて、g j で今日に戻ります。'] = { 'Press Ctrl+Q to finish, then g j to return to today.', 'Нажмите Ctrl+Q, затем g j, чтобы вернуться к сегодняшнему дню.' },
  ['g j は、どこにいても今日のページの一番下へ行きます。'] = { 'From anywhere, g j takes you to the bottom of today\'s page.', 'Откуда угодно g j ведёт в конец сегодняшней страницы.' },
  ['アプリを閉じるには、Esc のあと :q と打って Enter。設定（g T）から、いつでもまた練習できます。'] = { 'To close the app, press Esc, type :q and press Enter. You can practice again anytime from the settings (g T).', 'Чтобы закрыть программу, нажмите Esc, наберите :q и нажмите Enter. Повторить практику можно в настройках (g T).' },
  -- 一番下の行
  ['今日'] = { 'today', 'сегодня' }, ['書く '] = { 'write', 'писать' }, ['上'] = { 'up', 'вверх' }, ['前後'] = { 'prev/next', 'пред./след.' },
  ['検索'] = { 'search', 'поиск' }, ['リンク'] = { 'link', 'ссылка' }, ['設定'] = { 'settings', 'настройки' },
  -- 設定
  ['表示'] = { 'Display', 'Вид' }, ['言語'] = { 'Language', 'Язык' },
  ['画面の言葉。ノートの中身は書き換わりません'] = { 'Language of the interface. Your notes are not changed', 'Язык интерфейса. Сами заметки не меняются' },
  ['文字の大きさ'] = { 'Font size', 'Размер шрифта' }, ['端末のまま'] = { 'as in terminal', 'как в терминале' },
  ['←→ で変え、0 で端末のままに戻す。almanote を閉じると、端末の大きさも元に戻ります'] = { '←→ to change, 0 to go back to the terminal\'s size. Closing almanote restores the terminal', '←→ — изменить, 0 — вернуть размер терминала. После закрытия almanote размер восстановится' },
  ['Konsole に頼めませんでした。Ctrl と + か - で変えてください'] = { 'Could not reach Konsole. Use Ctrl with + or -', 'Не удалось обратиться к Konsole. Используйте Ctrl и + или -' },
  ['Konsole を全部閉じて開き直すと、この大きさになります（初めの1回だけ）'] = { 'Close all Konsole windows and reopen to get this size (only the first time)', 'Закройте все окна Konsole и откройте снова, чтобы применить размер (только в первый раз)' },
  ['kitty.conf に「allow_remote_control socket-only」と「listen_on unix:/tmp/kitty」を足して、kitty を開き直すと変えられます'] = { 'Add "allow_remote_control socket-only" and "listen_on unix:/tmp/kitty" to kitty.conf, then reopen kitty', 'Добавьте в kitty.conf «allow_remote_control socket-only» и «listen_on unix:/tmp/kitty», затем перезапустите kitty' },
  ['この端末では、ここから変えられません。Cmd と + か - で変えてください'] = { 'This terminal can\'t be changed from here. Use Cmd with + or -', 'В этом терминале отсюда изменить нельзя. Используйте Cmd и + или -' },
  ['この端末では、ここから変えられません。Ctrl と + か - で変えてください'] = { 'This terminal can\'t be changed from here. Use Ctrl with + or -', 'В этом терминале отсюда изменить нельзя. Используйте Ctrl и + или -' },
  ['書く画面の左の幅'] = { 'Left pane width', 'Ширина левой панели' }, ['gm の左の窓の幅'] = { 'Width of the left window in gm', 'Ширина левого окна в gm' },
  ['書いている行の高さ'] = { 'Position of the writing line', 'Положение строки ввода' },
  ['画面の上からどのくらいの所で書くか。100% で一番下'] = { 'How far down the screen you write. 100% is the very bottom', 'Насколько низко на экране вы пишете. 100% — самый низ' },
  ['書いた時刻'] = { 'Show time written', 'Время записи' }, ['行の先頭に時刻を出す。gt の小さい窓でも切り替えられます'] = { 'Show the time at the start of each line. gt also toggles it', 'Показывать время в начале строки. Также переключается через gt' },
  ['画像の幅'] = { 'Image width', 'Ширина изображений' }, ['窓の幅のどのくらいで画像を出すか'] = { 'Image width relative to the window', 'Ширина изображения относительно окна' },
  ['色'] = { 'Colors', 'Цвета' }, ['Enter で一覧から選ぶ。vim は端末の色のまま、ほかは背景と文字の色も変わる'] = { 'Enter opens the list. vim keeps your terminal\'s colors; the others also change the background and text', 'Enter — открыть список. vim оставляет цвета терминала, остальные меняют и фон, и текст' },
  ['↑↓ 選ぶ  Enter 決める  Esc やめる'] = { '↑↓ choose  Enter set  Esc cancel', '↑↓ выбрать  Enter — применить  Esc — отмена' },
  ['サムネイルの高さ'] = { 'Thumbnail height', 'Высота миниатюр' }, ['ページの URL を貼った時のサムネイルの行数'] = { 'Rows used by the thumbnail of a pasted page URL', 'Сколько строк занимает миниатюра вставленной страницы' },
  ['書く'] = { 'Writing', 'Письмо' }, ['1ブロックの行数'] = { 'Lines per block', 'Строк в блоке' },
  ['ここが一番下です'] = { 'This is the lowest level', 'Это самый нижний уровень' },
  ['Ctrl＋矢印で移動'] = { 'Move with Ctrl+arrows', 'Переход по Ctrl+стрелки' },
  ['Space オン・オフ  ←→ 種類  Esc 閉じる'] = { 'Space on/off  ←→ type  Esc close', 'Space вкл/выкл  ←→ тип  Esc закрыть' },
  ['gr や AI がリンクする時の区切りです。gm では、見えている範囲が1ブロックになります'] = { 'Used when gr or an AI links to a block. In gm, what you see is one block', 'Для ссылок через gr и AI. В gm блок — это то, что видно на экране' },
  ['日本語入力を自動で切る'] = { 'Turn off IME automatically', 'Отключать IME автоматически' }, ['ノーマルモードに戻った時に、日本語入力を切る'] = { 'Turn off the input method when returning to normal mode', 'Отключать метод ввода при возврате в обычный режим' },
  ['URL のタイトルを取ってくる'] = { 'Fetch titles for URLs', 'Загружать заголовки ссылок' },
  ['URL を貼ると、そのページへアクセスして、タイトルとサムネイルを付ける'] = { 'When you paste a URL, visit the page and add its title and thumbnail', 'При вставке ссылки открыть страницу и добавить заголовок и миниатюру' },
  ['場所'] = { 'Location', 'Место' }, ['Enter で、書いたものを置くフォルダを変える'] = { 'Press Enter to change the folder your notes are kept in', 'Enter — сменить папку, где хранятся заметки' },
  ['AI（MCP）'] = { 'AI (MCP)', 'ИИ (MCP)' }, ['書き方のマニュアル'] = { 'Writing manual', 'Правила записи' },
  ['Enter で開いて書き換える。AI は入れる前に必ずこれを読みます'] = { 'Press Enter to edit. The AI always reads this before adding anything', 'Enter — изменить. ИИ всегда читает это перед записью' },
  ['読む・探す'] = { 'Read and search', 'Читать и искать' }, ['AI がノートを読んだり、言葉で探したりする。オフなら、AI は書き込むだけで、中身は読めません'] = { 'Let the AI read and search your notes. When off, the AI can only write and cannot read anything', 'ИИ может читать и искать в записях. Если выключено, ИИ только записывает и ничего не может прочитать' },
  ['入れる'] = { 'Add', 'Добавлять' }, ['AI が話した言葉を今日のジャーナルに足す'] = { "Let the AI add your spoken words to today's journal", 'ИИ может добавлять сказанное вами в сегодняшний журнал' },
  ['直す・取り消す'] = { 'Fix and undo', 'Исправлять и отменять' }, ['AI が、自分で入れた言葉を直したり、最後に入れた話を整え直したり、取り消したりする'] = { 'Let the AI fix words it added itself, tidy up the last thing it added, or undo it', 'ИИ может исправлять добавленные им слова, приводить в порядок последнее добавленное и отменять его' },
  ['句読点'] = { 'Punctuation', 'Знаки' }, ['句読点・改行'] = { 'Punctuation + breaks', 'Знаки и переносы' },
  ['句読点と改行'] = { 'Punctuation and line breaks', 'Знаки препинания и переносы' }, ['Space でオン・オフ、←→ で「句読点」と「句読点・改行」。ジャーナルに長い文を貼ると（音声入力など）、、。？を足して、読みやすい所に空行を入れる。u で元に戻る。初めてオンにすると句読点の道具を入れる（約200MB）'] = { 'Space: on/off. ←→: punctuation only, or with breaks. When you paste long text into the journal (dictation etc.), add punctuation and blank lines where it reads well. Press u to undo. Turning it on for the first time installs the punctuation tool (about 200MB)', 'Space — вкл/выкл, ←→ — только знаки или и переносы. При вставке длинного текста в журнал (диктовка и т. п.) расставлять знаки препинания и пустые строки. u — отменить. При первом включении устанавливается инструмент (около 200 МБ)' },
  ['句読点の道具は、Windows ではまだ使えません'] = { 'The punctuation tool does not work on Windows yet', 'Инструмент пунктуации пока не работает в Windows' }, ['句読点の道具を入れています（約200MB）。終わるまで開いたままにしてください'] = { 'Installing the punctuation tool (about 200MB). Keep almanote open until it finishes', 'Устанавливается инструмент пунктуации (около 200 МБ). Не закрывайте almanote' },
  ['句読点の道具を入れました'] = { 'Punctuation tool installed', 'Инструмент пунктуации установлен' }, ['句読点の道具を入れられませんでした'] = { 'Could not install the punctuation tool', 'Не удалось установить инструмент пунктуации' },
  ['添付'] = { 'Attach', 'Прикреплять' }, ['AI が画像や資料を今日のジャーナルに付ける'] = { "Let the AI attach images and files to today's journal", 'ИИ может прикреплять изображения и файлы к сегодняшнему журналу' },
  ['開く'] = { 'open', 'открыть' }, ['オン'] = { 'on', 'вкл.' }, ['オフ'] = { 'off', 'выкл.' }, ['%d行'] = { '%d lines', '%d стр.' },
  ['↑↓ 選ぶ  ←→ 変える  Enter 開く・変える  Esc 閉じる'] = { '↑↓ select  ←→ change  Enter open/change  Esc close', '↑↓ выбор  ←→ изменить  Enter открыть/изменить  Esc закрыть' },
  ['設定を保存できませんでした: '] = { 'Could not save settings: ', 'Не удалось сохранить настройки: ' }, ['保存は自動  Ctrl+Q 設定へ戻る'] = { 'saved automatically  Ctrl+Q back to settings', 'сохраняется само  Ctrl+Q к настройкам' },
  ['設定を読めませんでした: '] = { 'Could not read settings: ', 'Не удалось прочитать настройки: ' },
  ['vault は設定（config.lua の dir か ALMANOTE_DIR）で決めてあります。そちらを変えてください'] = { 'The vault is set by dir in config.lua or by ALMANOTE_DIR. Change it there', 'Vault задан через dir в config.lua или ALMANOTE_DIR. Измените его там' },
  ['vault を変えました。almanote を開き直すと、そこに書くようになります'] = { 'Vault changed. Restart almanote to start writing there', 'Vault изменён. Перезапустите almanote, чтобы писать туда' },
  -- 書く・移動
  ['外でも同じ所が書き換えられていました。書いている方を残しました。外の版: '] = { 'The same place was also changed outside. Kept what you were writing. Other version: ', 'То же место изменилось извне. Оставлено то, что вы писали. Другая версия: ' },
  ['保存できませんでした: '] = { 'Could not save: ', 'Не удалось сохранить: ' }, ['画像 '] = { 'image ', 'изображение ' },
  ['ブロック%d'] = { 'Block %d', 'Блок %d' },
  ['↓ 画像の続き'] = { '↓ rest of image', '↓ продолжение изображения' }, ['↓ あと%d行'] = { '↓ %d more lines', '↓ ещё строк: %d' }, ['↑ 上に%d行（Shift+Tab）'] = { '↑ %d lines above (Shift+Tab)', '↑ выше строк: %d (Shift+Tab)' },
  ['ここが最後です'] = { 'This is the last one', 'Это последняя запись' }, ['ここが最初です'] = { 'This is the first one', 'Это первая запись' }, ['ここが一番上です'] = { 'This is the top', 'Это самый верх' },
  ['ジャーナルの中で使います'] = { 'This only works inside the journal', 'Это работает только внутри журнала' },
  ['ここにはまだ何も書いてありません'] = { 'Nothing written here yet', 'Здесь ещё ничего не написано' },
  ['もう目次に入っています。直すなら ga'] = { 'Already in the contents. Press ga to edit it', 'Уже в оглавлении. Изменить — ga' },
  ['文字がありません。ga で書いてください'] = { 'There is no text. Press ga to write a title', 'Текста нет. Напишите заголовок через ga' },
  ['中身が変わりました。もう一度押してください'] = { 'The text has changed. Please press it again', 'Текст изменился. Нажмите ещё раз' },
  ['目次: '] = { 'Contents: ', 'Оглавление: ' },
  ['本文の中で使います'] = { 'Use this in the text', 'Используйте это в тексте' },
  ['同じ名前のファイルがもうあります'] = { 'A file with that name already exists', 'Файл с таким именем уже есть' },
  ['保存できていないので、名前を変えません'] = { 'Not renamed: there are unsaved changes', 'Не переименовано: есть несохранённые изменения' },
  ['全部入っています'] = { 'Everything is in the contents', 'Всё уже в оглавлении' },
  ['この先は全部入っています'] = { 'Everything after this is in the contents', 'Всё дальше уже в оглавлении' },
  ['この前は全部入っています'] = { 'Everything before this is in the contents', 'Всё выше уже в оглавлении' },
  ['区切りは、ジャーナルの中で使います'] = { 'Dividers can only be used inside the journal', 'Разделители работают только внутри журнала' }, ['「%s」がありません'] = { '"%s" is missing', 'Нет раздела «%s»' },
  ['PNG 以外の画像を出すには ImageMagick が要ります（sudo apt install imagemagick）'] = { 'Showing images other than PNG needs ImageMagick (sudo apt install imagemagick)', 'Для показа изображений кроме PNG нужен ImageMagick (sudo apt install imagemagick)' },
  [' 画像を取ってきています…'] = { ' fetching image…', ' загрузка изображения…' }, ['。URL のまま残しました'] = { '. Left as a URL', '. Оставлено как ссылка' }, [' タイトルを取ってきています…'] = { ' fetching title…', ' загрузка заголовка…' },
  ['タイトルを取ってこられませんでした。URL のまま残しました'] = { 'Could not fetch the title. Left as a URL', 'Не удалось получить заголовок. Оставлено как ссылка' },
  ['画像は、ジャーナルの中で貼れます'] = { 'Images can only be pasted inside the journal', 'Изображения можно вставлять только внутри журнала' }, ['画像を貼るには道具が要ります。端末で: '] = { 'Pasting images needs a tool. In a terminal: ', 'Для вставки изображений нужна программа. В терминале: ' },
  ['貼れるもの（画像・ファイル・文字）がありません'] = { 'Nothing to paste (image, file or text)', 'Нечего вставлять (изображение, файл или текст)' }, ['almanote のファイルで使います'] = { 'Use this in an almanote file', 'Это работает в файлах almanote' },
  ['ジャーナルにまだ何も書いてありません'] = { 'Nothing written in the journal yet', 'В журнале ещё ничего нет' }, ['まだ何も書いてありません'] = { 'Nothing written yet', 'Ещё ничего не написано' },
  ['これより前はありません'] = { 'Nowhere further back', 'Дальше назад некуда' }, ['下にまだ何もありません'] = { 'Nothing below yet', 'Ниже пока ничего нет' },
  ['コピー元の行が変わっています。もう一度コピーしてください'] = { 'The copied line has changed. Copy it again', 'Скопированная строка изменилась. Скопируйте её снова' },
  ['そこへ飛ぶ'] = { 'go there', 'перейти' }, ['下に入れる'] = { 'insert below', 'вставить ниже' }, ['%s がありません'] = { '%s does not exist', '%s не существует' }, ['%s がまだありません'] = { '%s does not exist yet', '%s ещё не существует' },
  ['本文のその場所が見つかりません'] = { 'Cannot find that place in the text', 'Это место в тексте не найдено' }, ['Neovim 0.11 以上が必要です'] = { 'Neovim 0.11 or later is required', 'Нужен Neovim 0.11 или новее' },
  [' ↑↓ 選ぶ  Enter %s  Tab %s  Ctrl+↑↓ 履歴  Ctrl+D/U 右を送る  Esc 閉じる '] = { ' ↑↓ select  Enter %s  Tab %s  Ctrl+↑↓ history  Ctrl+D/U scroll preview  Esc close ', ' ↑↓ выбор  Enter %s  Tab %s  Ctrl+↑↓ история  Ctrl+D/U прокрутка  Esc закрыть ' },
  ['スマホ（USB）'] = { 'Phone (USB)', 'Телефон (USB)' },
  ['Enter で、USB でつないだスマホ（almanote lite）と合わせる'] = { 'Enter to sync with a phone (almanote lite) connected by USB', 'Enter — синхронизация с телефоном (almanote lite) по USB' },
  ['合わせる'] = { 'Sync', 'Синхронизировать' },
  ['自動で合わせる（オン・オフ）'] = { 'Sync automatically (on / off)', 'Синхронизировать автоматически (вкл. / выкл.)' },
  ['アプリを入れる・新しくする'] = { 'Install or update the app', 'Установить или обновить приложение' },
  ['控えを開く'] = { 'Open backups', 'Открыть резервные копии' },
  ['確かめています…'] = { 'Checking…', 'Проверка…' },
  ['実行中…'] = { 'Working…', 'Выполняется…' },
  ['↑↓ 選ぶ  Enter 実行  Esc 閉じる'] = { '↑↓ select  Enter run  Esc close', '↑↓ выбор  Enter выполнить  Esc закрыть' },
  ['AI（MCP）を使う'] = { 'Use AI (MCP)', 'Использовать ИИ (MCP)' },
  ['オフにすると、AI からは何もできません。入口も開かず、下の AI の設定も隠れます'] = { 'When off, AI can do nothing: no entry point is opened and the AI settings below are hidden', 'Если выключено, ИИ ничего не может: вход не открывается, настройки ИИ ниже скрыты' },
  ['行'] = { 'lines', 'строки' },
  ['ファイルの名前: '] = { 'File name: ', 'Имя файла: ' },
  ['この名前は使えません'] = { 'That name cannot be used', 'Это имя использовать нельзя' },
  ['名前をつけたファイルでは、gm は使いません'] = { 'gm is not used in named files', 'gm не используется в именованных файлах' },
  ['新しい%d件まで '] = { 'newest %d ', 'последние %d ' },
  ['目次'] = { 'contents', 'оглавление' }, ['本文'] = { 'text', 'текст' }, ['ブロック'] = { 'blocks', 'блоки' },
  ['目次を引用'] = { 'Quote contents', 'Цитата из оглавления' }, ['目次を検索'] = { 'Search contents', 'Поиск по оглавлению' }, ['本文へ飛ぶ'] = { 'go to the text', 'к тексту' },
  ['リンクの上で使います'] = { 'Use this on a link', 'Используется на ссылке' }, ['表示名: '] = { 'Name: ', 'Название: ' },
  ['目次を新しい形にできませんでした（'] = { 'Could not convert the contents lists (', 'Не удалось преобразовать оглавления (' }, ['目次を新しい形にしました（'] = { 'Contents lists converted to the new form (', 'Оглавления преобразованы в новый вид (' },
  -- 添付
  ['中身がありません'] = { 'The file is empty', 'Файл пуст' }, ['大きすぎます（50MB まで）'] = { 'Too large (50 MB max)', 'Слишком большой файл (до 50 МБ)' },
  [' は付けられない種類です（画像・PDF・文書・音声・動画だけ）'] = { ' is not an allowed type (images, PDF, documents, audio and video only)', ' — недопустимый тип (только изображения, PDF, документы, аудио и видео)' },
  ['url は http か https の URL にしてください'] = { 'url must be an http or https URL', 'url должен начинаться с http или https' }, ['curl がありません'] = { 'curl is not installed', 'curl не установлен' }, ['取ってこられませんでした'] = { 'Could not fetch it', 'Не удалось загрузить' },
  ['このパソコンや家の中の URL からは取ってこられません'] = { 'URLs on this computer or the local network are not allowed', 'Адреса этого компьютера и локальной сети недоступны' },
  ['ページの URL です。画像やファイルそのものの URL を渡すか、ページならリンクとして文章に入れてください'] = { 'That is a web page. Give the URL of the image or file itself, or put the page in the text as a link', 'Это веб-страница. Укажите адрес самого изображения или файла либо вставьте страницу в текст как ссылку' },
  ['ファイルが見つかりません。path は / から始まる場所にしてください'] = { 'File not found. path must start with /', 'Файл не найден. path должен начинаться с /' }, ['隠しフォルダや隠しファイルは付けられません'] = { 'Hidden files and folders cannot be attached', 'Скрытые файлы и папки прикреплять нельзя' },
  [' を写せませんでした: '] = { ' could not be copied: ', ' — не удалось скопировать: ' }, ['URL の中身が画像ではありませんでした'] = { 'The URL is not an image', 'По ссылке не изображение' }, ['画像を取ってこられませんでした'] = { 'Could not fetch the image', 'Не удалось загрузить изображение' },
  ['画像を置けませんでした'] = { 'Could not save the image', 'Не удалось сохранить изображение' }, ['画像を取り出せませんでした'] = { 'Could not read the image', 'Не удалось получить изображение' },
  ['送っています'] = { 'sending', 'отправка' }, ['入りました'] = { 'added', 'добавлено' }, ['送れませんでした'] = { 'could not send', 'не удалось отправить' }, ['almanote に送る'] = { 'Send to almanote', 'Отправить в almanote' }, ['写真やファイルを選ぶ'] = { 'Choose photos or files', 'Выбрать фото или файлы' },
  ['選ぶとすぐに、今日のジャーナルの一番下に付きます。このページは15分で使えなくなります。'] = { "Files are added to the bottom of today's journal as soon as you choose them. This page stops working after 15 minutes.", 'Файлы сразу добавляются в конец сегодняшнего журнала. Страница перестанет работать через 15 минут.' },
  ['このページで送れる数を超えました'] = { 'This page has reached its limit', 'Достигнут предел файлов для этой страницы' },
  -- 外への入口
  ['vault が見つかりません: '] = { 'vault not found: ', 'vault не найден: ' }, ['先に almanote を起動して、vault（置き場所）を決めてください。\n'] = { 'Start almanote first and choose a vault.\n', 'Сначала запустите almanote и выберите vault.\n' },
  ['ポート %d を開けません（%s）。もう動いていませんか。\n'] = { 'Cannot open port %d (%s). Is it already running?\n', 'Не удалось открыть порт %d (%s). Возможно, программа уже запущена.\n' }, ['外への入口を開いています…'] = { 'Opening the connection…', 'Открываю доступ извне…' },
  ['\nつながります。AI アプリのコネクタに、この URL を入れてください（鍵が入っているので、人に見せないでください）:\n\n  '] = { '\nReady. Add this URL as a connector in your AI app (it contains your key, so do not share it):\n\n  ', '\nГотово. Добавьте этот адрес как коннектор в приложении ИИ (в нём ваш ключ, никому его не показывайте):\n\n  ' },
  ['\nこの画面を開いている間だけ使えます。止めるには Ctrl+C。'] = { '\nWorks only while this is running. Press Ctrl+C to stop.', '\nРаботает, только пока открыто это окно. Остановить: Ctrl+C.' },
  ['\nTailscale の許可が要ります。この URL をブラウザで開いて、許可してください（1回だけ）:\n\n  '] = { '\nTailscale needs your permission. Open this URL in a browser and allow it (once only):\n\n  ', '\nНужно разрешение Tailscale. Откройте этот адрес в браузере и разрешите доступ (один раз):\n\n  ' },
  ['入口が閉じました。'] = { 'The connection closed. ', 'Доступ закрылся. ' }, ['ダウンロード先が分かりませんでした。ネットにつながっているか確かめてください。'] = { 'Could not find the download. Check your internet connection.', 'Не удалось найти файл для загрузки. Проверьте подключение к интернету.' },
  ['ダウンロードできませんでした。'] = { 'Download failed.', 'Не удалось скачать.' }, ['ファイルが壊れています（sha256 が合いません）。'] = { 'The file is damaged (sha256 does not match).', 'Файл повреждён (sha256 не совпадает).' }, ['展開できませんでした。'] = { 'Could not unpack it.', 'Не удалось распаковать.' },
  ['\nこの URL をブラウザで開いて、Tailscale にログインしてください（Google や GitHub のアカウントで入れます）:\n\n  '] = { '\nOpen this URL in a browser and log in to Tailscale (a Google or GitHub account works):\n\n  ', '\nОткройте этот адрес в браузере и войдите в Tailscale (подойдёт аккаунт Google или GitHub):\n\n  ' },
  ['\n\n待っています…'] = { '\n\nWaiting…', '\n\nОжидание…' }, ['ログインできませんでした。'] = { 'Could not log in. ', 'Не удалось войти. ' }, ['sudo tailscale up を試してください。'] = { 'Try sudo tailscale up. ', 'Попробуйте sudo tailscale up. ' },
  ['外の AI から使うには Tailscale が要ります。https://tailscale.com/download からアプリを入れてログインし、もう一度 almanote mcp web を動かしてください。'] = { 'Using almanote from an outside AI needs Tailscale. Install the app from https://tailscale.com/download, log in, and run almanote mcp web again.', 'Для доступа из внешнего ИИ нужен Tailscale. Установите приложение с https://tailscale.com/download, войдите и снова запустите almanote mcp web.' },
  ['外の AI から使うには、入口になる Tailscale（無料）が要ります。\nalmanote の中に入れます。管理者権限は要らず、このコマンドの間だけ動きます。入れますか？ [Y/n] '] = { 'Using almanote from an outside AI needs Tailscale (free).\nIt will be installed inside almanote, needs no admin rights, and runs only during this command. Install it? [Y/n] ', 'Для доступа из внешнего ИИ нужен Tailscale (бесплатно).\nОн установится внутрь almanote, без прав администратора, и работает только во время этой команды. Установить? [Y/n] ' },
  ['やめました。'] = { 'Cancelled.', 'Отменено.' }, ['Tailscale を入れています…'] = { 'Installing tailscale…', 'Устанавливаю Tailscale…' }, ['ログインしました。'] = { 'Logged in.', 'Вход выполнен.' }, ['Tailscale につながりませんでした。'] = { 'Could not connect to Tailscale.', 'Не удалось подключиться к Tailscale.' },
  -- vault
  [' は別の場所へのリンクなので、移せません'] = { ' is a link to another place and cannot be moved', ' — ссылка на другое место, переместить нельзя' }, ['同じフォルダの中には移せません'] = { 'Cannot move into the same folder', 'Нельзя переместить внутрь той же папки' }, [' には、もう何か入っています'] = { ' is not empty', ' — папка не пуста' },
  ['控えを取れなかったので、移していません。'] = { 'Nothing was moved, because the backup failed. ', 'Ничего не перемещено: не удалось сделать копию. ' }, ['移せませんでした。'] = { 'Could not move it. ', 'Не удалось переместить. ' }, ['（控え: '] = { '(backup: ', '(копия: ' }, ['控え: '] = { 'backup: ', 'копия: ' },
  ['フォルダではありません'] = { 'Not a folder', 'Это не папка' }, ['書き込めない場所です'] = { 'Cannot write there', 'Туда нельзя записывать' },
  ['日付の名前（か index）のノートが、もう%d個あります。暦ノートとして使われ、一番上に作成日・名前・リンクの行が足されます。'] = { 'There are already %d notes named by date (or index). They will be used as calendar notes, and lines with the date, name and links will be added at the top.', 'Там уже есть заметки с датой в имени (или index): %d. Они станут календарными заметками, и в начало добавятся строки с датой, названием и ссылками.' },
  ['決めてあった vault が見つかりません: '] = { 'The chosen vault was not found: ', 'Выбранный vault не найден: ' }, ['vault（書いたものを置くフォルダ）を決めてください。'] = { 'Choose a vault (the folder your notes are kept in).', 'Выберите vault (папку, где хранятся заметки).' },
  ['外付けのディスクなら、つないでからもう一度起動してください（Esc でやめる）。'] = { 'If it is on an external disk, connect it and start again (Esc to quit).', 'Если он на внешнем диске, подключите диск и запустите снова (Esc — выйти).' }, ['このままでよければ Enter。別の場所なら、書き換えて Enter。'] = { 'Press Enter to accept, or type another place and press Enter.', 'Enter — принять. Или впишите другое место и нажмите Enter.' },
  ['Tab でフォルダの名前を補えます。無いフォルダは作ります。Esc でやめます。'] = { 'Tab completes folder names. Missing folders are created. Esc cancels.', 'Tab дополняет имена папок. Недостающие папки создаются. Esc — отмена.' }, ['あとで変える時は almanote --vault です。'] = { 'To change it later, use gT or almanote --vault.', 'Изменить позже: gT или almanote --vault.' },
  ['ここを使いますか？'] = { 'Use this place?', 'Использовать это место?' }, ['名前が almanote になりました。'] = { 'The app is now called almanote.', 'Приложение теперь называется almanote.' }, ['今までのジャーナルが '] = { 'Your journal is in ', 'Ваш журнал находится в ' }, [' にあります。vault（置く場所）を決めてください。'] = { '. Choose a vault for it.', '. Выберите для него vault.' },
  [' に移す（先に控えを取ります）'] = { ' — move it here (a backup is made first)', ' — переместить сюда (сначала делается копия)' }, ['2  今のまま '] = { '2  Keep using ', '2  Оставить ' }, [' を使う'] = { '', '' }, ['3  別の場所に移す'] = { '3  Move it somewhere else', '3  Переместить в другое место' },
  ['Esc でやめます。決めるまで、ジャーナルには触りません。'] = { 'Esc cancels. Your journal is not touched until you decide.', 'Esc — отмена. Пока вы не решите, журнал не изменится.' }, ['）'] = { ')', ')' }, ['）: '] = { '): ', '): ' }, ['（Tab）'] = { ' (Tab)', ' (Tab)' }, ['番号: '] = { 'Number: ', 'Номер: ' }, [' を、どこに移しますか。'] = { ' — where should it go?', ' — куда переместить?' },
  ['書いたパスが、そのまま新しい vault になります。Tab で補えます。Esc で戻ります。'] = { 'The path you type becomes the new vault. Tab completes. Esc goes back.', 'Указанный путь станет новым vault. Tab — дополнить. Esc — назад.' }, ['vault を決められませんでした: '] = { 'Could not set the vault: ', 'Не удалось задать vault: ' }, ['（移しました。控えもあります）'] = { ' (moved, with a backup)', ' (перемещено, есть копия)' },
  ['週のファイルを新しい形に移せませんでした（'] = { 'Could not convert the weekly files (', 'Не удалось преобразовать недельные файлы (' }, ['週のファイルを新しい形に移しました（'] = { 'Converted the weekly files (', 'Недельные файлы преобразованы (' },
}

local AT = { en = 1, ru = 2 }

function M.set(code) M.code = M.NAMES[code] and code or 'ja' end

function M.t(s)
  local e = AT[M.code] and M.TEXT[s]
  return e and e[AT[M.code]] or s
end

local HEAD = { ['# 目次'] = { '# Contents', '# Содержание' }, ['# ジャーナル'] = { '# Journal', '# Журнал' }, ['# 本文'] = { '# Text', '# Текст' } }
local DAYS = { en = { 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat' }, ru = { 'вс', 'пн', 'вт', 'ср', 'чт', 'пт', 'сб' } }
local MONTHS = {
  en = { 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December' },
  ru = { 'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь', 'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь' },
}

--- 日の決まった見出し（目次・ジャーナル）の、画面に出す形
function M.head(line) return HEAD[line] and HEAD[line][AT[M.code]] or line end

--- 見出しやリンクに出す名前（dates.label の、今の言葉での形）
function M.label(name)
  local ja, kind = dates.label(name), dates.kind(name)
  if M.code == 'ja' then return ja end
  if kind == 'month' then return MONTHS[M.code][tonumber(name:sub(6))] end
  if kind == 'year' then return name end
  if kind == 'week' then
    local n, m, a, b = ja:match('^第(.-)週（(%d+)/(%d+)〜(%d+)）$')
    local many = n:find('〜', 1, true)
    n = n:gsub('〜', '–')
    if M.code == 'en' then return ('%s %s (%s/%s–%s)'):format(many and 'Weeks' or 'Week', n, m, a, b) end
    return ('%s %s (%s–%s.%02d)'):format(many and 'Недели' or 'Неделя', n, a, b, m)
  end
  return ja
end

--- ページの名前（dates.title の、今の言葉での形）
function M.title(name)
  local kind = dates.kind(name)
  if M.code == 'ja' or kind == 'index' or kind == 'note' then return dates.title(name) end
  if kind == 'day' then
    local y, m, d = name:match('(%d+)%-(%d+)%-(%d+)')
    return ('%s (%s)'):format(name, DAYS[M.code][os.date('*t', os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })).wday])
  end
  if kind == 'year' then return name end
  local month = MONTHS[M.code][tonumber(name:sub(6, 7))] .. ' ' .. name:sub(1, 4)
  return kind == 'month' and month or month .. ' · ' .. M.label(name)
end

return M
