#!/bin/bash
# Проверка супер-приложения на эмуляторе: запуск, шторка, экран плагинов, переключение в плагин и обратно.
# Скриншоты и журнал — в out/.
set +e
APK=$1
PKG=com.kbju.kbju_tracker
UI="python3 tools/smoke/ui.py"
mkdir -p out
shot() { sleep "${2:-3}"; adb exec-out screencap -p > "out/$1.png"; adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb shell cat /sdcard/ui.xml > "out/$1.xml"; echo "--- $1"; }
step() { echo "$1" >> out/steps.txt; }

adb install -r "$APK" > out/install.txt 2>&1 || { step "install FAIL"; cat out/install.txt; exit 1; }
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
shot 01_start 25
[ -n "$(adb shell pidof $PKG)" ] && step "start OK" || step "start FAIL"

$UI tap "Plugins" && step "handle OK" || step "handle FAIL"
shot 02_drawer
$UI has "Macro Tracker" && step "drawer shows KBJU OK" || step "drawer shows KBJU FAIL"

$UI tap "Turn on and off" && step "manage OK" || step "manage FAIL"
shot 03_plugins
ALL=("Expiry" "Winter Language" "Chess" "Minesweeper" "Winter Music" "Winter Paint" "Drawing lessons" "Winter Walks" "Forest survival" "Mog Battle" "Winter Guitar" "Shifts & pay" "Focus")
for p in "${ALL[@]}"; do $UI tapscroll "$p" && step "toggle $p OK" || step "toggle $p FAIL"; sleep 1; done
shot 04_plugins_on 2
adb shell input keyevent 4
shot 05_back 2

n=0
for p in "${ALL[@]}"; do
  n=$((n+1))
  $UI tap "Plugins" >/dev/null; sleep 2
  $UI tap "$p" && step "open $p OK" || step "open $p FAIL"
  shot "06_${n}_${p// /_}" 8
  if [ -z "$(adb shell pidof $PKG)" ]; then
    step "$p alive FAIL (crash)"
    adb logcat -d -s AndroidRuntime:E flutter:E > "out/crash_${n}.txt"
    adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 15
  else
    step "$p alive OK"
  fi
  # закрыть разрешения/диалоги, если открылись (например, геолокация)
  $UI tap "Don’t allow" >/dev/null 2>&1 || $UI tap "Don't allow" >/dev/null 2>&1 || true
done
# вернуться в «Сапёр», чтобы проверить «Назад»
$UI tap "Plugins" >/dev/null; sleep 2; $UI tap "Minesweeper" >/dev/null; sleep 4

# «Назад» на главном экране плагина — обратно в КБЖУ (шторка уже закрыта).
adb shell input keyevent 4
shot 07_back_to_kbju 4
[ -n "$(adb shell pidof $PKG)" ] && step "back keeps app OK" || step "back keeps app FAIL"
$UI has "Male" && step "back returns to KBJU OK" || step "back returns to KBJU FAIL"
$UI tap "Plugins" >/dev/null; sleep 2
shot 08_drawer_after 2

# Вкладки: анкета → «Спорт» с новыми программами, вкладки «Учёба» больше нет.
adb shell am force-stop $PKG
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 15
# поля анкеты по порядку: возраст, рост, вес
$UI edit 0 && adb shell input text 25; sleep 1
$UI edit 1 && adb shell input text 178; sleep 1
$UI edit 2 && adb shell input text 75; sleep 1
adb shell input keyevent 4; sleep 1  # спрятать клавиатуру
$UI tapscroll "Calculate and start" && step "onboarding OK" || step "onboarding FAIL"
shot 09_after_onboarding 6
# после анкеты — окно «Новое: плагины»: включить все (ниже понадобятся Шахматы)
$UI tap "Select all" >/dev/null; sleep 1
$UI tap "Done" >/dev/null && sleep 3
# с выбранными плагинами сразу открывается шторка — закрыть её
$UI has "Turn on and off" && { adb shell input keyevent 4; sleep 2; }
$UI has "Study" && step "no Study tab FAIL" || step "no Study tab OK"
$UI tap "Sport" && step "sport tab OK" || step "sport tab FAIL"
shot 10_sport 3
for p in "Full body: A / B / C" "Beginner: machines" "Upper / Lower" "Push / Pull / Legs" "Dumbbells at home" "Home cardio circuit"; do
  $UI tapscroll "$p" && step "program $p OK" || step "program $p FAIL"; sleep 1
done
shot 11_programs 2
[ -n "$(adb shell pidof $PKG)" ] && step "sport alive OK" || step "sport alive FAIL"
# Инструменты — вверху вкладки «Спорт».
SZ=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1); W=${SZ%x*}; H=${SZ#*x}
totop() { for i in 1 2 3 4; do adb shell input swipe $((W/2)) $((H/3)) $((W/2)) $((H*4/5)) 300; sleep 0.5; done; }
totop
$UI tap "Circuit timer" && step "circuit timer OK" || step "circuit timer FAIL"
shot 12_timer 3
if $UI has "Tabata 20/10"; then step "timer modes OK"; adb shell input keyevent 4; sleep 2; else step "timer modes FAIL"; fi

# Рецепты → план питания на неделю.
$UI tap "Food" >/dev/null; sleep 2
$UI tapscroll "Recipes" >/dev/null; sleep 2
if $UI tapscroll "Weekly meal plan"; then
  step "meal plan OK"
  shot 13_meal_plan 3
  $UI has "Monday" && step "meal plan days OK" || step "meal plan days FAIL"
  adb shell input keyevent 4; sleep 1
else
  step "meal plan FAIL"; shot 13_meal_plan 1
fi
$UI has "Weekly meal plan" && { adb shell input keyevent 4; sleep 1; }

# Шахматы: лобби игр с друзьями без входа показывает, что нужен вход.
$UI tap "Plugins" >/dev/null; sleep 2
$UI tap "Chess" >/dev/null; sleep 5
shot 14_chess 2
$UI tapscroll "С другом по сети" && step "chess online lobby OK" || step "chess online lobby FAIL"
shot 15_chess_lobby 4
$UI has "Нужен вход на сервер друзей" && step "lobby asks login OK" || step "lobby asks login FAIL"
adb shell input keyevent 4; sleep 2
[ -n "$(adb shell pidof $PKG)" ] && step "chess alive OK" || step "chess alive FAIL"

# Шахматы → камера: превью с рамкой, кнопки «Белые» / «Чёрные» (без ключа Gemini — просит ключ).
$UI tapscroll "Камера: лучший ход" && step "chess camera open OK" || step "chess camera open FAIL"
for i in 1 2 3 4 5 6; do
  sleep 2
  $UI tap "While using the app" >/dev/null 2>&1 && break
done
sleep 6
shot 16_chess_camera 2
$UI has "Белые" && $UI has "Чёрные" && step "camera buttons OK" || step "camera buttons FAIL"
$UI tap "Белые" >/dev/null; sleep 3
shot 17_chess_camera_white 1
$UI has "ключ Gemini" && step "camera asks key OK" || step "camera asks key FAIL"
$UI tap "Как пользоваться" >/dev/null; sleep 2
shot 18_chess_camera_help 1
$UI tap "Понятно" >/dev/null; sleep 1
adb shell input keyevent 4; sleep 2
[ -n "$(adb shell pidof $PKG)" ] && step "camera alive OK" || step "camera alive FAIL"

# Шахматы на четверых: партия «каждый сам за себя» с ботами, ход, подсказка, анализ.
$UI tapscroll "Шахматы на четверых" && step "chess4 open OK" || step "chess4 open FAIL"
shot 19_chess4_setup 2
# Задачи, мои партии, игра по сети.
$UI tap "Задачи" >/dev/null; sleep 2
$UI has "Решено" && step "chess4 puzzles OK" || step "chess4 puzzles FAIL"
$UI tap "Следующая нерешённая" >/dev/null; sleep 2
shot 24_chess4_puzzle 1
$UI has "Мат в 1 ход" && step "chess4 puzzle open OK" || step "chess4 puzzle open FAIL"
adb shell input keyevent 4; sleep 1; adb shell input keyevent 4; sleep 2
$UI tap "Мои партии" >/dev/null; sleep 2
$UI has "Сыгранные партии" && step "chess4 games OK" || step "chess4 games FAIL"
adb shell input keyevent 4; sleep 2
$UI tap "По сети" >/dev/null; sleep 3
shot 25_chess4_online 1
$UI has "На четверых по сети" && step "chess4 online OK" || step "chess4 online FAIL"
adb shell input keyevent 4; sleep 2
$UI tap "Уроки" >/dev/null; sleep 2
$UI tap "Доска и ходы" >/dev/null; sleep 2
shot 26_chess4_lesson 1
$UI has "Урок" && step "chess4 lesson OK" || step "chess4 lesson FAIL"
adb shell input keyevent 4; sleep 1; adb shell input keyevent 4; sleep 2
$UI tap "Достижения" >/dev/null; sleep 2
$UI has "Первая победа" && step "chess4 achievements OK" || step "chess4 achievements FAIL"
adb shell input keyevent 4; sleep 2
$UI tap "Вид доски" >/dev/null; sleep 2
$UI tap "Дерево" >/dev/null; sleep 1
shot 27_chess4_look 1
$UI has "Звуки ходов" && step "chess4 look OK" || step "chess4 look FAIL"
adb shell input keyevent 4; sleep 2
$UI tap "Задача дня" >/dev/null; sleep 3
shot 28_chess4_daily 1
$UI has "Задача дня" && step "chess4 daily OK" || step "chess4 daily FAIL"
adb shell input keyevent 4; sleep 2
$UI tapscroll "Играть" && step "chess4 play OK" || step "chess4 play FAIL"
sleep 4
# Клетка доски на экране (красные снизу): столбец c, горизонталь r (с нуля).
cell_tap() {
  read X1 Y1 X2 Y2 < <($UI bounds "Доска на четверых")
  local cs=$(( (X2 - X1) / 14 ))
  adb shell input tap $(( X1 + $1 * cs + cs / 2 )) $(( Y1 + (13 - $2) * cs + cs / 2 ))
}
cell_tap 4 1; sleep 1; cell_tap 4 3
sleep 12
shot 20_chess4_game 1
$UI has "Твой ход" && step "chess4 bots moved OK" || step "chess4 bots moved FAIL"
$UI tap "Подсказка" >/dev/null; sleep 5
shot 21_chess4_hint 1
$UI has "Подсказка:" && step "chess4 hint OK" || step "chess4 hint FAIL"
$UI tap "Анализ позиции" && sleep 8
shot 22_chess4_analysis 1
$UI has "Лучшие ходы" && $UI has "Зелёные" && step "chess4 analysis OK" || step "chess4 analysis FAIL"
adb shell input keyevent 4; sleep 2
adb shell input keyevent 4; sleep 2
# Наверх к выбору режима.
read W H < <(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1 | tr x ' ')
adb shell input swipe $((W / 2)) $((H / 3)) $((W / 2)) $((H * 4 / 5)) 400; sleep 1
adb shell input swipe $((W / 2)) $((H / 3)) $((W / 2)) $((H * 4 / 5)) 400; sleep 1
$UI tap "2 на 2" >/dev/null; sleep 1
$UI tapscroll "Играть" >/dev/null; sleep 6
shot 23_chess4_teams 1
$UI has "команда" >/dev/null; adb shell input keyevent 4; sleep 2
# Crazyhouse (2 на 2 уже выбран).
adb shell input swipe $((W / 2)) $((H / 3)) $((W / 2)) $((H * 4 / 5)) 400; sleep 1
$UI tapscroll "Crazyhouse" >/dev/null; sleep 1
$UI tapscroll "Играть" >/dev/null; sleep 6
shot 29_chess4_crazy 1
$UI has "запас" && step "chess4 crazyhouse OK" || step "chess4 crazyhouse FAIL"
adb shell input keyevent 4; sleep 2
[ -n "$(adb shell pidof $PKG)" ] && step "chess4 alive OK" || step "chess4 alive FAIL"

adb logcat -d -s AndroidRuntime:E flutter:E flutter:W > out/logcat.txt
cat out/steps.txt
grep -q FAIL out/steps.txt && exit 1 || exit 0
