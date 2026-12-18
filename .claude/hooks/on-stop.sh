#!/bin/zsh
# Claude 每次要收工时运行：代码变过才编译 + 跑单元测试；没过就把错误交回去继续修，最多三次
cd "$CLAUDE_PROJECT_DIR" || exit 2
mkdir -p .build
stamp=.build/check.passed tries=.build/check.tries log=.build/check.log
now=$(git ls-files -co --exclude-standard -z -- Sources Tests Package.swift | sort -z | xargs -0 shasum 2>/dev/null | shasum)
if [[ -f $stamp && "$(<$stamp)" == "$now" ]]; then rm -f $tries; exit 0; fi

if ./test.sh > $log 2>&1 < /dev/null; then
  print -r -- "$now" > $stamp; rm -f $tries; exit 0
fi
echo x >> $tries
if (( $(wc -l < $tries) > 3 )); then
  rm -f $tries
  echo '{"systemMessage": "单元测试连续三次没通过，先停下来了，代码还有问题"}'
  exit 0
fi
echo "单元测试没通过：" >&2
# 先给出错的那几行（编译错误、没过的测试），再给日志结尾
grep -E "error:|✘" $log | head -n 40 | cut -c1-400 >&2
echo "…… 日志结尾：" >&2
tail -n 20 $log | cut -c1-400 >&2
echo "修好真正的原因，不要改测试来凑。如果是测试本身不对，停下来说明。" >&2
exit 2
