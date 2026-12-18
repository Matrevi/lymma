// 单仓库流水线。任务定义从受保护的 main 获取，Gitee 触发器和凭据由 Jenkins 管理。
def event
def selected
def scopes

timeout(time: 45, unit: 'MINUTES') {
    node('linux') {
        try {
            stage('检出与合并验证') {
                deleteDir()
                checkout scm
                def meta = sh(script: 'python3 ci/prepare.py', returnStdout: true).trim()
                event = readJSON(text: meta, returnPojo: true)
                currentBuild.description = event.mode + ' ' + event.source.take(12)
                sh 'mkdir -p build'
                writeFile file: 'build/source.json', text: meta
            }
            stage('A 仓库与规格') {
                withEnv(['BASE=' + event.base]) {
                    sh 'make check'
                }
                def report = readJSON(file: 'build/checks.json', returnPojo: true)
                selected = report.jobs
                scopes = report.scopes.join(' ')
                archiveArtifacts artifacts: 'build/source.json,build/checks.json', followSymlinks: false
                if (selected.contains('C')) {
                    stash name: 'apple-source', includes: '**/*', excludes: '.git/**,build/**,**/__pycache__/**'
                }
            }
            if (selected.contains('B') && !selected.contains('C')) {
                stage('B 共享包') {
                    sh 'python3 -m tools.repo job --job B'
                }
            }
            if (selected.contains('D')) {
                stage('D 备份') {
                    sh 'python3 -m tools.repo job --job D'
                }
            }
            if (selected.contains('F')) {
                stage('F 专项联测') {
                    withEnv(['CI_SCOPES=' + scopes]) {
                        sh 'python3 -m tools.repo job --job F'
                    }
                }
            }
            if (selected.contains('G')) {
                stash name: 'docker-source', includes: 'docker/**,services/**,tools/*.py'
            }
        } finally {
            deleteDir()
        }
    }
    if (selected.contains('G')) {
        stage('G 容器编排与冒烟') {
            node('linux && docker-isolated') {
                try {
                    deleteDir()
                    unstash 'docker-source'
                    sh 'python3 -m tools.repo job --job G'
                } finally {
                    deleteDir()
                }
            }
        }
    }
    if (selected.contains('C')) {
        stage('B/C 双端构建与测试') {
            node('macos') {
                try {
                    deleteDir()
                    unstash 'apple-source'
                    sh 'python3 -m tools.repo job --job B'
                    sh 'python3 -m tools.repo job --job C'
                } finally {
                    deleteDir()
                }
            }
        }
    }
}

if (selected.contains('E')) {
    stage('E 配对设备验收') {
        timeout(time: 24, unit: 'HOURS') {
            def record = input message: '核对提交 ' + event.source + ' 的配对设备测试结果',
                ok: '验收通过', submitter: 'lymma-reviewers',
                parameters: [string(name: 'EVIDENCE', defaultValue: '', description: '脱敏验收记录编号')]
            if (!(record ==~ /[a-zA-Z0-9_.-]{1,100}/)) {
                error '缺少有效验收记录编号'
            }
            currentBuild.description += ' / ' + record
        }
    }
}

// 只有受信主分支或匹配的候选标签能归档。长时间等待后重新确认提交。
if (event.mode != 'pr') {
    stage('交付仓库工具包') {
        timeout(time: 10, unit: 'MINUTES') {
            node('linux') {
                try {
                    deleteDir()
                    checkout scm
                    def fresh = readJSON(text: sh(script: 'python3 ci/prepare.py', returnStdout: true).trim(),
                                         returnPojo: true)
                    if (fresh.source != event.source || fresh.tree != event.tree || fresh.mode != event.mode) {
                        error '主分支或标签已更新，停止本次交付'
                    }
                    withEnv(['BASE=' + event.base]) {
                        sh 'make dist && make verify-dist'
                    }
                    archiveArtifacts artifacts: 'build/dist/lymma-repo.zip,build/dist/manifest.json',
                                     fingerprint: true, followSymlinks: false
                } finally {
                    deleteDir()
                }
            }
        }
    }
}
