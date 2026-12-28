// Jenkinsfile — multibranch pipeline for arcana-ios
// Adapted from the existing single-branch pipeline (the legacy ios-app job ran
// an older XML-embedded version of this script; the repo's current Jenkinsfile
// is the more mature one with nohup/heartbeat for Mac mini disconnects + the
// docker sonar-scanner-cli workaround for the Homebrew scanner /api/batch bug).
//
// Key differences from the previous single-branch version:
//   * `pollSCM` trigger removed                        — Jenkins multibranch + GitHub webhook drive triggers
//   * Checkout uses dynamic BRANCH_NAME / CHANGE_BRANCH instead of hardcoded `origin/main`
//   * Deploy to TestFlight + Arch Qube Metrics gated `when { branch 'main' }` — PRs skip TF push
//   * SonarQube is a real blocking quality gate (plain project key, CE-task poll) — Community Build rejects pullrequest.* params
//   * Preserves `agent none` + per-stage `agent { label 'macos' }` — iOS needs Mac mini for xcodebuild + fastlane

pipeline {
    agent none
    environment {
        PROJECT_NAME = 'arcana-ios'
        VERSION      = '1.0.0'
    }
    options {
        // Whole-run safety net only. The real limits are per stage (inside `steps`), because this
        // one also counts time queued for executors: on 2026-09-25 PR-13 waited ~1h for built-in
        // executors during the Renovate wave, hit the old 120-min cap in "Arch Qube Metrics" and was
        // ABORTED with every check green — then sat unnoticed for 6 days.
        timeout(time: 8, unit: 'HOURS')
        // PR builds: a newer push aborts the older build (frees executors + locks; Renovate PRs stacked 5 builds 2026-12-09).
        // main / release branches: abortPrevious=false -> queue, never cut a release/sign/push midway.
        disableConcurrentBuilds(abortPrevious: env.CHANGE_ID != null)
        buildDiscarder(logRotator(numToKeepStr: '10', artifactNumToKeepStr: '1'))
        timestamps()
    }
    stages {
        stage('Checkout') {
            agent { label 'macos' }
            steps {
                // Counts execution only: the stage's agent is allocated before `steps`, so time spent
                // queued for a Mac mini / built-in executor is not charged against this limit.
                timeout(time: 15, unit: 'MINUTES') {
                    script {
                        echo "Branch: ${env.BRANCH_NAME ?: 'unknown'}"
                        echo "PR: ${env.CHANGE_ID ?: 'no'} (target: ${env.CHANGE_TARGET ?: 'n/a'})"
                    }
                    withCredentials([usernamePassword(credentialsId: 'github-credentials',
                            usernameVariable: 'GIT_USER', passwordVariable: 'GIT_PASS')]) {
                        sh '''
                            TARGET_REF="${BRANCH_NAME:-main}"
                            # PR builds: BRANCH_NAME is PR-N, real source ref is CHANGE_BRANCH
                            if [ -n "${CHANGE_ID:-}" ] && [ -n "${CHANGE_BRANCH:-}" ]; then
                                TARGET_REF="${CHANGE_BRANCH}"
                            fi
                            echo "Checking out ref: ${TARGET_REF}"
                            # The credential helper reads the token from the environment, so it is neither in an
                            # argument nor in the .git/config of the workspace, where a URL would leave it.
                            REPO=https://github.com/jrjohn/arcana-ios.git
                            HELPER='!f() { echo "username=${GIT_USER}"; echo "password=${GIT_PASS}"; }; f'
                            if [ -d .git ]; then
                                git remote set-url origin "${REPO}"
                                git -c credential.helper= -c credential.helper="${HELPER}" fetch --tags --force --progress \
                                    "${REPO}" +refs/heads/*:refs/remotes/origin/*
                                git checkout -f "origin/${TARGET_REF}"
                            else
                                git -c credential.helper= -c credential.helper="${HELPER}" clone --branch "${TARGET_REF}" "${REPO}" .
                            fi
                            git log -1 --oneline
                        '''
                    }
                }
            }
        }
        stage('Build') {
            agent { label 'macos' }
            steps {
                // Counts execution only: the stage's agent is allocated before `steps`, so time spent
                // queued for a Mac mini / built-in executor is not charged against this limit.
                timeout(time: 30, unit: 'MINUTES') {
                    sh '''
                        export PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
                        set -o pipefail
                        xcodebuild -resolvePackageDependencies \
                            -project arcana-ios.xcodeproj \
                            -scheme arcana-ios 2>&1 | tail -3 || true
                        # Real exit code, decoupled from the log-filtering grep below. Grep
                        # legitimately returns 1 on a clean build since xcodebuild's actual
                        # success line is "** BUILD SUCCEEDED **", not "Build succeeded" —
                        # the old "| grep ... || true" chain swallowed genuine build failures too.
                        BUILD_LOG="/tmp/arcana-ios-build-$(printf '%s' "${BRANCH_NAME}" | tr -c 'A-Za-z0-9_.-' '-').log"
                        xcodebuild \
                            -project arcana-ios.xcodeproj \
                            -scheme arcana-ios \
                            -configuration Release \
                            -destination 'generic/platform=iOS' \
                            CODE_SIGNING_ALLOWED=NO \
                            build > "${BUILD_LOG}" 2>&1
                        RC=$?
                        grep -E "error:|BUILD SUCCEEDED|BUILD FAILED" "${BUILD_LOG}" | tail -5 || true
                        exit $RC
                    '''
                }
            }
        }
        stage('Test + Coverage') {
            // One simulator run at a time across ALL branches: concurrent runs on the shared
            // "iPhone 17" simulator and DerivedData made results unreliable (2026-09-30: 105 of 323
            // tests failed while another branch was testing, ~25 when run alone). Stage-level
            // options run before the agent is allocated, so a waiting build holds no Mac mini executor.
            options { lock('ci-ios-simulator') }
            agent { label 'macos' }
            steps {
                // Counts execution only: the stage's agent is allocated before `steps`, so time spent
                // queued for a Mac mini / built-in executor is not charged against this limit.
                timeout(time: 45, unit: 'MINUTES') {
                    sh '''
                        export PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
                        caffeinate -i &
                        CAFFEINE_PID=$!

                        DERIVED=${HOME}/jenkins-agent/DerivedData/arcana-ios

                        SIM_ID=$(xcrun simctl list devices available | grep "iPhone 17" | grep -v unavailable | head -1 | grep -oE '[0-9A-F-]{36}' | head -1)
                        if [ -n "$SIM_ID" ]; then
                            xcrun simctl boot "$SIM_ID" 2>/dev/null || true
                        fi

                        # Per-branch scratch files. They used to be fixed paths, so a second branch's build
                        # found the first one's PID file and "resumed" (and reported) the OTHER branch's run.
                        SAFE=$(printf '%s' "${BRANCH_NAME}" | tr -c 'A-Za-z0-9_.-' '-')
                        XCRESULT="/tmp/arcana-ios-tests-${SAFE}.xcresult"
                        LOG="/tmp/xcode-test-${SAFE}.log"
                        PID_FILE="/tmp/xcode-test-${SAFE}.pid"
                        RC_FILE="/tmp/xcode-test-${SAFE}.rc"

                        # Launch xcodebuild with nohup so it survives Mac Mini agent disconnects
                        # If already running from a previous attempt, just resume waiting
                        if [ -f "${PID_FILE}" ] && kill -0 "$(cat ${PID_FILE})" 2>/dev/null; then
                            echo "Resuming wait for existing xcodebuild (PID $(cat ${PID_FILE}))..."
                        else
                            echo "Starting fresh xcodebuild test..."
                            rm -rf "${XCRESULT}" "${LOG}" "${RC_FILE}"
                            # Parallel testing is off: with it on, xcodebuild clones the simulator and a clone
                            # that fails to launch the UI-test runner ("Simulator device failed to launch
                            # ...xctrunner") makes the run exit 65 although every test passed (PR-17 #2).
                            # The wrapper records xcodebuild's exit code in RC_FILE, so the result survives
                            # an agent disconnect + resume (the old bare `nohup xcodebuild &` lost it and
                            # test failures never failed the build).
                            nohup sh -c 'xcodebuild \
                                -project arcana-ios.xcodeproj \
                                -scheme arcana-ios \
                                -destination "platform=iOS Simulator,name=iPhone 17" \
                                -enableCodeCoverage YES \
                                -derivedDataPath "$1" \
                                -resultBundlePath "$2" \
                                -skipPackagePluginValidation \
                                -parallel-testing-enabled NO \
                                test; echo $? > "$3"' sh "${DERIVED}" "${XCRESULT}" "${RC_FILE}" > "${LOG}" 2>&1 &
                            echo $! > "${PID_FILE}"
                        fi

                        # Heartbeat poll loop — emits output every 60s to keep agent alive
                        XCODE_PID=$(cat "${PID_FILE}")
                        echo "Waiting for xcodebuild PID ${XCODE_PID}..."
                        while kill -0 "${XCODE_PID}" 2>/dev/null; do
                            sleep 60
                            echo "xcodebuild running... ($(wc -l < ${LOG} 2>/dev/null || echo 0) lines)"
                        done
                        echo "xcodebuild done"
                        rm -f "${PID_FILE}"
                        echo "=== xcode-test.log (last 40 lines) ==="
                        tail -40 "${LOG}" 2>/dev/null || echo "(log missing or empty)"
                        echo "=== ERRORS ONLY ===" && grep -E "error:|Build FAILED" "${LOG}" 2>/dev/null | head -20 || true

                        python3 scripts/xcresult_to_sonar_coverage.py "${XCRESULT}" coverage-report.xml \
                            || echo "Coverage conversion failed (non-fatal)"

                        kill $CAFFEINE_PID 2>/dev/null || true

                        # Test gate: xcodebuild's own exit code (0 only when every test passed).
                        TEST_RC=$(cat "${RC_FILE}" 2>/dev/null || echo "missing")
                        rm -f "${RC_FILE}"
                        echo "xcodebuild test exit code: ${TEST_RC}"
                        # Swift Testing can record an issue outside any test (e.g. the app host touching a
                        # live dependency: "Test «unknown» recorded an issue") and xcodebuild still exits 0.
                        # Treat any recorded issue / failed test run as a failure too.
                        # `|| true`: grep -c prints 0 AND exits 1 when nothing matches; Jenkins runs sh with -e,
                        # so without it a clean run aborted right here (PR-17 #5: TEST SUCCEEDED, stage FAILED).
                        ISSUES=$(grep -cE "recorded an issue|Test run with .* failed" "${LOG}" 2>/dev/null || true)
                        ISSUES=${ISSUES:-0}
                        echo "recorded test issues: ${ISSUES}"
                        if [ "${TEST_RC}" != "0" ] || [ "${ISSUES}" -gt 0 ]; then
                            echo "=== FAILED TESTS ==="
                            grep -E "Test case .* failed|recorded an issue|error: -\\[" "${LOG}" 2>/dev/null | sort -u | head -60
                            exit 1
                        fi
                    '''
                    // Stash coverage + sources for sonar stage on master
                    stash includes: 'coverage-report.xml,arcana-ios/Sources/**,arcana-iosTests/**,sonar-project.properties,tools/arch-qube.version', name: 'sonar-inputs', allowEmpty: true
                    // Whole tree (minus build output) for safe-qube on built-in: secrets and Package.resolved can be
                    // anywhere, so the sonar-inputs subset would make it blind to most of the repo.
                    stash includes: '**', excludes: '**/.git/**,**/.build/**,**/DerivedData/**,**/build/**,**/*.xcresult/**,**/coverage/**', name: 'safe-qube-src', allowEmpty: true
                }
            }
            post {
                always {
                    // Shut down simulators so runtime daemons don't leak + pin the Mac mini
                    // (load spiked to 66, flapped the agent 2026-06-01). Stage-level so it runs on macos.
                    sh 'export PATH=/opt/homebrew/bin:$PATH; xcrun simctl shutdown all || true; killall Simulator 2>/dev/null || true'
                }
            }
        }
        stage('SonarQube Analysis') {
            // Run on Jenkins built-in node (has sonar-scanner CLI + curl + devops_default network = SonarQube access)
            agent { label 'built-in' }
            steps {
                // Counts execution only: the stage's agent is allocated before `steps`, so time spent
                // queued for a Mac mini / built-in executor is not charged against this limit.
                timeout(time: 30, unit: 'MINUTES') {
                    unstash 'sonar-inputs'
                    sh '''
                        # Debug: verify what unstash actually delivered (sonar said arcana-ios/Sources
                        # missing in 2026-05-22 build #2 despite host ls showing it).
                        echo "=== WORKSPACE = ${WORKSPACE} ==="
                        echo "=== pwd ==="
                        pwd
                        echo "=== top-level workspace ==="
                        ls -la "${WORKSPACE}/" | head -10
                        echo "=== arcana-ios/Sources/ on host ==="
                        ls -la "${WORKSPACE}/arcana-ios/Sources/" 2>&1 | head -5
                        echo "=== inside sonar-scanner-cli container ==="
                        docker run --rm -v "${WORKSPACE}:/usr/src" sonarsource/sonar-scanner-cli:11 \
                            sh -c 'pwd && ls -la /usr/src/arcana-ios/Sources/' 2>&1 | head -10 || true
                        echo "=== end debug ==="
                    '''
                    // Blocking quality gate (hardened 2026-06-19, was a fake catchError
                    // SUCCESS/UNSTABLE wrapper that swallowed the gate). NO sonar.pullrequest.*
                    // params: this is SonarQube Community Build, which rejects them and fails
                    // the scan. waitForQualityGate() needs a server->Jenkins webhook (not
                    // configured), so poll the compute-engine task named in
                    // .scannerwork/report-task.txt then read the gate status; exit 1 if not OK.
                    // The built-in node has curl but no jq, so parse JSON with grep.
                    withSonarQubeEnv('SonarQube') {
                        script {
                            // Explicit projectBaseDir so sonar-scanner-cli docker mount root
                            // is unambiguous (default WORKDIR semantics behave differently
                            // across image versions).
                            sh """sonar-scanner \
                              -Dsonar.projectBaseDir=\${WORKSPACE} \
                              -Dsonar.projectKey=ios-app \
                              -Dsonar.projectName="iOS App" \
                              -Dsonar.sources=arcana-ios/Sources \
                              -Dsonar.exclusions=**/DerivedData/**,**/*.xcassets/**,**/build/** \
                              -Dsonar.coverage.exclusions=**/Mocks/**,**/*Mock*.swift,**/*Stub*.swift \
                              -Dsonar.coverageReportPaths=coverage-report.xml \
                              -Dsonar.scm.disabled=true"""
                        }
                        sh '''
                            set -e
                            # Not in the log, and to curl through stdin: arguments are visible to other processes.
                            set +x
                            TOKEN="${SONAR_AUTH_TOKEN:-$SONAR_TOKEN}"
                            RT="${WORKSPACE}/.scannerwork/report-task.txt"
                            [ -f "$RT" ] || { echo "report-task.txt not found — scanner did not run"; exit 1; }
                            CE_TASK_ID=$(grep '^ceTaskId=' "$RT" | cut -d= -f2-)
                            echo "CE task id: $CE_TASK_ID"
                            ANALYSIS_ID=""
                            for i in $(seq 1 60); do
                                RESP=$(printf 'user = "%s:"\\n' "$TOKEN" | curl -s -K - "$SONAR_HOST_URL/api/ce/task?id=$CE_TASK_ID")
                                ST=$(echo "$RESP" | grep -o '"status":"[A-Z_]*"' | head -1 | cut -d'"' -f4)
                                echo "  CE status: ${ST:-?} (try $i)"
                                if [ "$ST" = "SUCCESS" ]; then
                                    ANALYSIS_ID=$(echo "$RESP" | grep -o '"analysisId":"[^"]*"' | head -1 | cut -d'"' -f4)
                                    break
                                elif [ "$ST" = "FAILED" ] || [ "$ST" = "CANCELED" ]; then
                                    echo "CE task ended $ST"; exit 1
                                fi
                                sleep 5
                            done
                            [ -n "$ANALYSIS_ID" ] || { echo "CE task did not finish in time"; exit 1; }
                            GATE=$(printf 'user = "%s:"\\n' "$TOKEN" | curl -s -K - "$SONAR_HOST_URL/api/qualitygates/project_status?analysisId=$ANALYSIS_ID")
                            GST=$(echo "$GATE" | grep -o '"status":"[A-Z]*"' | head -1 | cut -d'"' -f4)
                            echo "Quality gate: ${GST:-UNKNOWN}"
                            if [ "$GST" != "OK" ]; then
                                echo "--- gate response ---"; echo "$GATE"
                                exit 1
                            fi
                        '''
                    }
                }
            }
        }
        stage('Safe Qube') {
            // safe-qube (jrjohn/arcana-safe-qube). OBSERVE MODE: a failing scan marks this stage
            // UNSTABLE and keeps the build green; the report is archived. Runs on built-in like
            // Architecture Qube (the Mac mini has no docker), from the safe-qube-src stash.
            agent { label 'built-in' }
            steps {
                timeout(time: 20, unit: 'MINUTES') {
                    unstash 'safe-qube-src'
                    withCredentials([usernamePassword(credentialsId: 'github-credentials', usernameVariable: 'SQ_GH_USER', passwordVariable: 'GITHUB_TOKEN')]) {
                    script {
                        def sqRc = sh(returnStatus: true, script: """
                            SQ="arcana-safe-qube-\$(printf '%s' "\${BRANCH_NAME}-\${BUILD_NUMBER}" | tr -c 'A-Za-z0-9_.-' '-')"
                            trap 'docker rm -fv "\$SQ" >/dev/null 2>&1 || true' EXIT
                            # sh skips the EXIT trap when Jenkins stops the step (abort, timeout): make TERM a normal exit
                            trap 'exit 143' TERM INT HUP
                            docker rm -fv "\$SQ" 2>/dev/null || true
                            SQ_IMG="arcana.boo/arcana/safe-qube:\$(tr -d '[:space:]' < tools/safe-qube.version)"
                            docker image inspect "\$SQ_IMG" >/dev/null 2>&1 || docker pull -q "\$SQ_IMG" >/dev/null \\
                                || { echo "\$SQ_IMG not pullable — NOT a pass"; exit 1; }
                            docker create --name "\$SQ" -v /src -v /output "\$SQ_IMG" \\
                                scan /src --framework ios --ci --format json,markdown,sarif,pr-comment -o /output >/dev/null
                            tar --exclude=./.git --exclude=./safe-qube-reports -C . -cf - . | docker cp - "\$SQ":/src
                            set +e
                            docker start -a "\$SQ"
                            SQ_RC=\$?
                            set -e
                            mkdir -p safe-qube-reports
                            docker cp "\$SQ":/output/. safe-qube-reports/ 2>/dev/null || true
                            # PR builds: one summary comment on the PR (edited on each build). Token via env NAME only.
                            if [ -n "\${CHANGE_ID:-}" ]; then
                                SQ_REPO=\$(printf '%s' "\${CHANGE_URL:-}" | sed -E 's#https://github.com/([^/]+/[^/]+)/pull/.*#\\1#')
                                docker run --rm -e GITHUB_TOKEN --volumes-from "\$SQ" "\$SQ_IMG" \\
                                    pr-comment /output/safe-qube-pr-comment.md --repo "\$SQ_REPO" --pr "\$CHANGE_ID" || true
                            fi
                            exit \$SQ_RC
                        """)
                        archiveArtifacts artifacts: 'safe-qube-reports/**', allowEmptyArchive: true
                        // BLOCKING (P3): a critical finding, or a scan that could not run, fails the build;
                        // below threshold without a critical is a warning (UNSTABLE). Exit codes: safe-qube 0.6.0.
                        if (sqRc == 3) {
                            // stage-only warning: a build marked UNSTABLE is reported to GitHub as a FAILED check
                            catchError(buildResult: 'SUCCESS', stageResult: 'UNSTABLE') {
                                error('safe-qube: below threshold (no critical) — see safe-qube-reports')
                            }
                        } else if (sqRc != 0) {
                            error("safe-qube: critical finding or scan failure (exit ${sqRc}) — see safe-qube-reports")
                        }
                    }
                    }
                }
            }
        }

        stage('Architecture Qube') {
            // Blocking: arch-qube exits non-zero if the architecture score is below
            // --threshold 90. DinD-safe: this Jenkins talks to the HOST daemon, so a
            // `-v $(pwd):/project` bind mount resolves to a stray host path and scans an
            // empty tree. Instead copy the source IN via a tar stream and the report OUT
            // with docker cp, both through anonymous volumes (/src, /output) that exist
            // for the container. Runs on 'built-in' (has docker + devops_default network,
            // same as the SonarQube stage) — unstash since stage agents get fresh workspaces.
            agent { label 'built-in' }
            steps {
                // Counts execution only: the stage's agent is allocated before `steps`, so time spent
                // queued for a Mac mini / built-in executor is not charged against this limit.
                timeout(time: 20, unit: 'MINUTES') {
                    // The whole tree: the README claims check needs README.md and docs/readme-claims.yaml
                    unstash 'safe-qube-src'
                    sh '''
                        # Branch in the name: BUILD_NUMBER restarts at 1 on every PR branch, so PR-14 #1 and
                        # PR-15 #1 both used arcana-arch-qube-ios-1 and PR-14's `docker rm -f` deleted PR-15's
                        # container mid-stage ("destination ...:/src must be a directory", 2026-09-30).
                        AQ="arcana-arch-qube-ios-$(printf '%s' "${BRANCH_NAME}-${BUILD_NUMBER}" | tr -c 'A-Za-z0-9_.-' '-')"
                        trap 'docker rm -fv "$AQ" >/dev/null 2>&1 || true' EXIT
                        trap 'exit 143' TERM INT HUP
                        docker rm -fv "$AQ" 2>/dev/null || true
                        # Version pinned in tools/arch-qube.version (shared with tools/arch-check.sh).
                        # ghcr.io first (public, multi-arch), then arcana.boo. Never :latest — a silent
                        # fallback to latest already broke another template's CI when latest moved.
                        V="$(tr -d '[:space:]' < tools/arch-qube.version)"
                        IMG=""
                        for cand in "ghcr.io/jrjohn/arch-qube:$V" "arcana.boo/arcana/arch-qube:$V"; do
                            if docker image inspect "$cand" >/dev/null 2>&1 || docker pull -q "$cand" >/dev/null 2>&1; then
                                IMG="$cand"; break
                            fi
                        done
                        [ -n "$IMG" ] || { echo "arch-qube $V image unavailable (ghcr.io, arcana.boo) — NOT a pass"; exit 2; }
                        docker create --name "$AQ" --network devops_default \
                            -v /src -v /output \
                            "$IMG" \
                            scan /src --framework ios --no-ai --ci \
                            --format json,markdown -o /output --threshold 90 || exit 1
                        # Same exclusions as tools/arch-check.sh.
                        tar --exclude=./.git --exclude=./DerivedData --exclude=./build \
                            --exclude=./.build --exclude=./arch-qube-reports -C . -cf - . \
                            | docker cp - "$AQ":/src || exit 1
                        docker start -a "$AQ"
                        AQ_RC=$?
                        mkdir -p arch-qube-reports
                        docker cp "$AQ":/output/. arch-qube-reports/ 2>/dev/null || true
                        docker rm -fv "$AQ" 2>/dev/null || true
                        exit $AQ_RC
                    '''
                }
            }
        }
        stage('Arch Qube Metrics') {
            // Metrics script writes to shared report dir, only run for main.
            when { branch 'main' }
            agent { label 'built-in' }
            steps {
                // Counts execution only: the stage's agent is allocated before `steps`, so time spent
                // queued for a Mac mini / built-in executor is not charged against this limit.
                timeout(time: 10, unit: 'MINUTES') {
                    catchError(buildResult: 'SUCCESS', stageResult: 'SUCCESS') {
                        sh "bash /data/projects/_scripts/arch-qube-metrics.sh \$(pwd) arcana-ios || true"
                    }
                }
            }
        }
        stage('Deploy to TestFlight') {
            // Only push to TestFlight on main — PR builds stop at SonarQube.
            when { branch 'main' }
            agent { label 'macos' }
            steps {
                // Counts execution only: the stage's agent is allocated before `steps`, so time spent
                // queued for a Mac mini / built-in executor is not charged against this limit.
                timeout(time: 45, unit: 'MINUTES') {
                    catchError(buildResult: 'SUCCESS', stageResult: 'UNSTABLE') {
                        withCredentials([
                            file(credentialsId: 'asc-api-key', variable: 'ASC_KEY_PATH'),
                            string(credentialsId: 'asc-key-id', variable: 'ASC_KEY_ID'),
                            string(credentialsId: 'asc-issuer-id', variable: 'ASC_ISSUER_ID'),
                            string(credentialsId: 'match-password', variable: 'MATCH_PASSWORD')
                        ]) {
                            sh '''
                                export PATH=/opt/homebrew/opt/ruby/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
                                export LC_ALL=en_US.UTF-8
                                export LANG=en_US.UTF-8
                                bundle install --quiet
                                bundle exec fastlane beta
                            '''
                        }
                    }
                }
            }
            post {
                success {
                    archiveArtifacts artifacts: 'build/*.ipa', allowEmptyArchive: true
                }
            }
        }
    }
    post {
        success { echo "iOS build SUCCESS: ${PROJECT_NAME} v${VERSION} branch=${env.BRANCH_NAME ?: '?'} pr=${env.CHANGE_ID ?: 'no'}" }
        failure { echo "iOS build FAILED: ${PROJECT_NAME} branch=${env.BRANCH_NAME ?: '?'} pr=${env.CHANGE_ID ?: 'no'}" }
        always  { echo "Build ${BUILD_NUMBER} done" }
    }
}
