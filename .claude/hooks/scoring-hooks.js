// Hooks за Claude Code в проекта score_sheet.
//
//   node scoring-hooks.js post  – PostToolUse (Edit|Write): форматира .dart файла
//                                 и отбелязва, ако е пипнат код за точкуването.
//   node scoring-hooks.js stop  – Stop: ако има отбелязани промени, пуска
//                                 flutter test test/scoring_test.dart веднъж.
//
// flutter test стартира бавно (~1.5 мин), затова тестовете се пускат
// в края на хода, а не след всяка редакция.

const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const projectDir = process.env.CLAUDE_PROJECT_DIR || process.cwd();
const marker = path.join(projectDir, '.claude', '.scoring-dirty');
const mode = process.argv[2];

function readStdin() {
  try {
    return JSON.parse(fs.readFileSync(0, 'utf8') || '{}');
  } catch {
    return {};
  }
}

function run(cmd, args, timeoutMs) {
  return spawnSync(cmd, args, {
    cwd: projectDir,
    shell: true, // dart/flutter са .bat файлове в Windows
    encoding: 'utf8',
    timeout: timeoutMs,
  });
}

const input = readStdin();

if (mode === 'post') {
  const file = (input.tool_input && input.tool_input.file_path) || '';
  if (!file.endsWith('.dart')) process.exit(0);

  run('dart', ['format', `"${file}"`], 60_000);

  const rel = path.relative(projectDir, file).split(path.sep).join('/');
  if (/^(lib\/scoring\/|lib\/models\/|test\/scoring_test\.dart$)/.test(rel)) {
    fs.writeFileSync(marker, rel + '\n', { flag: 'a' });
  }
  process.exit(0);
}

if (mode === 'stop') {
  if (!fs.existsSync(marker)) process.exit(0);
  fs.unlinkSync(marker);

  const res = run('flutter', ['test', 'test/scoring_test.dart'], 280_000);
  const out = `${res.stdout || ''}${res.stderr || ''}`;
  if (res.status === 0) {
    console.log(JSON.stringify({ systemMessage: 'Тестовете за точкуването минаха.' }));
    process.exit(0);
  }

  const tail = out.split(/\r?\n/).slice(-60).join('\n');
  if (input.stop_hook_active) {
    // Вече сме блокирали веднъж в този ход – не зацикляме, само уведомяваме.
    console.log(JSON.stringify({
      systemMessage: 'Тестовете за точкуването все още падат (test/scoring_test.dart).',
    }));
    process.exit(0);
  }
  console.log(JSON.stringify({
    decision: 'block',
    reason:
      'flutter test test/scoring_test.dart пада след промените в точкуването. ' +
      'Поправи кода (или теста, ако той е грешен) преди да приключиш.\n\n' + tail,
  }));
  process.exit(0);
}
