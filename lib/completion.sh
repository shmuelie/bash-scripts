#!/usr/bin/env bash
# Shared Bash/zsh completion contracts. Never source command libraries here:
# their initialization can load user scripts or change process/session state.
# shellcheck disable=SC2034 # State is consumed by the shell-specific adapters.

_shm_completion_commands() {
    printf '%s\n' \
        ado-npm-token compare-package-version copilot-config copilot-instruction \
        copilot-launch-plan \
        copilot-lsp copilot-marketplace copilot-mcp copilot-plugin \
        copilot-session copilot-session-maintenance copilot-skill dev-setup dev-tunnel \
        dotnet-sdk-install dotnet-tool format-duration git-branch-list \
        git-branch-remove git-branch-switch git-config-set git-repo-new \
        git-repo-repair git-repo-switch git-restore git-stale-branch git-stash-restore \
        git-stash-save git-status-segment git-status-summary git-sync \
        git-tag-list git-worktree-add git-worktree-current git-worktree-list \
        git-worktree-lock git-worktree-move git-worktree-new git-worktree-path \
        git-worktree-prune git-worktree-remove git-worktree-repair \
        git-worktree-root git-worktree-switch git-worktree-unlock \
        git-worktree-update git-worktree-update-all github-account \
        github-issue github-label github-milestone github-pr github-release \
        github-repo github-run github-workflow in-location installed-apps \
        is-elevated is-ssh-session node-alias node-version npm-package nvm-config \
        package-update perf-record pip-package repair-global-json reset-terminal \
        service-process start-copilot start-vscode terminal-config \
        tmux-restore-copilot tmux-resurrect-copilot-save uv-package \
        uv-tool vscode-chat vscode-ext
}

_shm_completion_contract() {
    _shm_options='-h --help'
    _shm_subcommands=''
    local preview='--dry-run --whatif' verbose='-v --verbose'
    local repo='--path -C' target='-C --repository-path --path'
    local filters='--id --repository --branch --cwd --summary --updated-before --older-than'
    case "$_shm_cmd" in
        git-worktree-add) _shm_options+=" $repo --worktree-path --stay-in-directory --confirm $preview $verbose" ;;
        git-worktree-new) _shm_options+=" $repo --worktree-path -k --kind -u --user --no-prefix --stay-in-directory --confirm $preview $verbose" ;;
        git-worktree-switch) _shm_options+=" $target" ;;
        git-worktree-remove) _shm_options+=" $target --keep-branch --delete-branch --delete-branch=true --delete-branch=false --delete-branch=1 --delete-branch=0 --force --confirm $preview $verbose" ;;
        git-worktree-lock) _shm_options+=" $target --reason $preview $verbose" ;;
        git-worktree-unlock) _shm_options+=" $target $preview $verbose" ;;
        git-worktree-move) _shm_options+=" $target --force $preview $verbose" ;;
        git-worktree-list) _shm_options+=" $repo --json" ;;
        git-worktree-current|git-worktree-root|git-worktree-path) _shm_options+=" $repo" ;;
        git-worktree-prune) _shm_options+=" $repo --expire $preview $verbose" ;;
        git-worktree-repair) _shm_options+=" -C --repository-path $preview $verbose" ;;
        git-worktree-update) _shm_options+=" $repo --check-remote --github-account --no-github-account-resolve --changed-only --json $preview $verbose" ;;
        git-worktree-update-all) _shm_options+=" $repo --organization --name --exclude --jobs --check-remote --github-account --no-github-account-resolve --changed-only --table --json $preview $verbose" ;;
        git-sync) _shm_options+=" $repo --no-prune --github-account --no-github-account-resolve --json $preview $verbose" ;;
        git-status-summary) _shm_options+=" $repo --json --string" ;;
        git-status-segment) _shm_options+=' --no-change-counts --no-color --ps1' ;;
        git-stale-branch) _shm_options+=" $repo --remote --user --all --include-never-pushed --include-pr-status --json" ;;
        git-branch-list) _shm_options+=" $repo --local --remote --json" ;;
        git-tag-list) _shm_options+=" $repo --name --json" ;;
        git-branch-switch) _shm_options+=" $repo --create --create-new --track --discard-changes --force --confirm $preview" ;;
        git-branch-remove) _shm_options+=" $repo --remote --force --confirm $preview" ;;
        git-stash-save) _shm_options+=" $repo --keep-index --include-untracked --include-ignored --all --message --json --confirm $preview $verbose" ;;
        git-stash-restore) _shm_options+=" $repo --stash --confirm $preview" ;;
        git-config-set) _shm_options+=" $repo --scope --confirm $preview" ;;
        git-restore) _shm_options+=" $repo --include-index --source --confirm $preview" ;;
        git-repo-new) _shm_options+=" --root --org --name --branch --no-recurse-submodules --shallow $preview $verbose" ;;
        git-repo-repair) _shm_options+=" --root --org --name --json $preview $verbose" ;;
        git-repo-switch) _shm_options+=" --org --root --branch --worktree --confirm $preview $verbose" ;;
        copilot-session)
            _shm_subcommands='list select resume rename remove import'
            case "$_shm_operation" in
                list) _shm_options+=" $filters --all --remote --limit --skip-event-count --json" ;;
                select) _shm_options+=" $filters --first --selector --stay-in-directory $preview" ;;
                remove) _shm_options+=" $preview" ;;
                import) _shm_options+=" --name --working-directory --validate-only --json $preview" ;;
            esac ;;
        copilot-session-maintenance)
            _shm_subcommands='repair-events compress merge'
            case "$_shm_operation" in
                repair-events) _shm_options+=" --no-backup $preview" ;;
                compress) _shm_options+=" --keep --no-backup $preview" ;;
                merge) _shm_options+=" --remove-source $preview" ;;
            esac ;;
        copilot-mcp)
            _shm_subcommands='list get add remove enable disable'
            case "$_shm_operation" in
                list) _shm_options+=' --source --detailed --show-secrets --json' ;;
                get) _shm_options+=' --show-secrets --json' ;;
                add) _shm_options+=" --transport --command --arg --url --env --header --tools --timeout --show-secrets --pass-thru --json $preview" ;;
                remove|enable|disable) _shm_options+=" $preview" ;;
            esac ;;
        copilot-plugin)
            _shm_subcommands='list install update uninstall enable disable'
            case "$_shm_operation" in
                list) _shm_options+=' --json' ;;
                install) _shm_options+=" --from-github --descriptor-digest --bundle-digest --schema-version $preview" ;;
                update) _shm_options+=" --all $preview" ;;
                uninstall|enable|disable) _shm_options+=" $preview" ;;
            esac ;;
        copilot-marketplace)
            _shm_subcommands='list add remove browse update'
            case "$_shm_operation" in
                list|browse) _shm_options+=' --json' ;;
                remove|update) _shm_options+=" $preview" ;;
            esac ;;
        copilot-config)
            _shm_subcommands='list get set rm'
            case "$_shm_operation" in
                list) _shm_options+=' --scope --repo --local --json' ;;
                get) _shm_options+=' --scope --repo --local' ;;
                set|rm) _shm_options+=" --scope --repo --local $preview" ;;
            esac ;;
        copilot-skill)
            _shm_subcommands='list add remove enable disable'
            case "$_shm_operation" in
                list) _shm_options+=' --source --json' ;;
                add) _shm_options+=" --project $preview" ;;
                remove|enable|disable) _shm_options+=" $preview" ;;
            esac ;;
        copilot-instruction)
            _shm_subcommands='list'
            [[ "$_shm_operation" != list ]] || _shm_options+=' --location --json' ;;
        copilot-lsp)
            _shm_subcommands='list'
            [[ "$_shm_operation" != list ]] || _shm_options+=' --json' ;;
        dev-tunnel)
            case "$_shm_operation" in
                '') _shm_subcommands='version user list show create update delete delete-all host connect port access token set unset clusters limits echo ping' ;;
                user) _shm_subcommands='login logout show' ;;
                port) _shm_subcommands='list show create update delete' ;;
                access) _shm_subcommands='list create delete reset' ;;
                *)
                    _shm_options+=" $preview --json --yes --confirm --timeout"
                    case "$_shm_operation" in
                        user/login) _shm_options+=' --github --use-device-code-auth' ;;
                        list) _shm_options+=' --labels --all-labels --limit' ;;
                        create) _shm_options+=' --description --labels --expiration --allow-anonymous' ;;
                        update) _shm_options+=' --description --add-labels --remove-labels --expiration' ;;
                        host) _shm_options+=' --port-number --protocol --description --labels --expiration --allow-anonymous' ;;
                        port/show|port/delete|access/list|access/reset) _shm_options+=' --port-number' ;;
                        port/create) _shm_options+=' --port-number --protocol --description --labels' ;;
                        port/update) _shm_options+=' --port-number --description --add-labels --remove-labels' ;;
                        access/create) _shm_options+=' --port-number --anonymous --tenant --organization --repo --deny --scopes --expiration --index' ;;
                        access/delete) _shm_options+=' --port-number --index' ;;
                        token) _shm_options+=' --scopes --output-file --show-token' ;;
                        clusters) _shm_options+=' --ping' ;;
                        echo) _shm_options+=' --port --protocol --interface' ;;
                        ping) _shm_options+=' --size --interval' ;;
                    esac
                    case "$_shm_operation" in
                        host|connect|echo|ping|user/login) _shm_options="${_shm_options/ --json/}" ;;
                    esac ;;
            esac ;;
        start-copilot|copilot-launch-plan)
            _shm_options+=' --no-resume --resume-latest --resume-session --no-auto-resume --show-picker --include-unnamed --defer-resume --selector --no-allow-all --no-experimental --no-default-deny-tools --assisted-approval --allow-all-tools --usage-output-file --enable-mcp-server --disable-mcp-server --model --reasoning-effort --agent --mode --context --add-dir --log-level --output-format --session-id --name -C --change-dir --plan'
            _shm_options+=' --prompt -p --interactive -i --fleet --auto-tier --dynamic-retrieval --mouse --no-mouse --sandbox --sync-session --trust-folder --decision --choice --blind --disable-client-telemetry --extension-preload --additional-mcp-config --mcp-github-auth'
            _shm_options+=' --remote --no-remote --terminal-progress --no-terminal-progress'
            if [[ "$_shm_cmd" == start-copilot ]]; then
                _shm_options+=" --passthru $preview"
            else
                _shm_options+=' --json'
            fi ;;
        tmux-resurrect-copilot-save)
            _shm_options+=" --delay --stagger $preview $verbose" ;;
        tmux-restore-copilot)
            _shm_options+=" --session-id --mode --delay --shell $preview $verbose" ;;
        github-account)
            _shm_subcommands='list switch'
            case "$_shm_operation" in
                list) _shm_options+=' --hostname --active-only --json' ;;
                switch) _shm_options+=" --hostname --json $preview" ;;
            esac ;;
        github-repo)
            _shm_subcommands='list view'
            case "$_shm_operation" in
                list) _shm_options+=' --owner --fork --source --archived --visibility --limit --account --hostname --json' ;;
                view) _shm_options+=' --account --hostname --json' ;;
            esac ;;
        github-issue)
            _shm_subcommands='list view create edit close'
            case "$_shm_operation" in
                list) _shm_options+=' --repo -R --state --label --assignee --author --milestone --search --limit --account --hostname --json' ;;
                view) _shm_options+=' --repo -R --account --hostname --json' ;;
                create) _shm_options+=" --title --body --label --assignee --milestone --repo -R --account --hostname --json $preview" ;;
                edit) _shm_options+=" --title --body --add-label --remove-label --add-assignee --remove-assignee --milestone --repo -R --account --hostname --json $preview" ;;
                close) _shm_options+=" --reason --comment --repo -R --account --hostname --json $preview" ;;
            esac ;;
        github-label)
            _shm_subcommands='list set'
            case "$_shm_operation" in
                list) _shm_options+=' --repo -R --search --limit --account --hostname --json' ;;
                set) _shm_options+=" --description --color --repo -R --account --hostname --json $preview" ;;
            esac ;;
        github-milestone)
            _shm_subcommands='list'
            [[ "$_shm_operation" != list ]] || _shm_options+=' --repo -R --state --account --hostname --json' ;;
        github-pr)
            _shm_subcommands='list view create edit checks merge close'
            case "$_shm_operation" in
                list) _shm_options+=' --repo -R --state --base --head --author --assignee --label --draft --search --limit --account --hostname --json' ;;
                view) _shm_options+=' --repo -R --account --hostname --json' ;;
                create) _shm_options+=" --title --body --base --head --draft --label --reviewer --assignee --repo -R --account --hostname --json $preview" ;;
                edit) _shm_options+=" --title --body --base --add-label --remove-label --add-reviewer --remove-reviewer --add-assignee --remove-assignee --repo -R --account --hostname --json $preview" ;;
                checks) _shm_options+=' --required --repo -R --account --hostname --json' ;;
                merge) _shm_options+=" --method --delete-branch --auto --subject --body --repo -R --account --hostname --yes --confirm --json $preview" ;;
                close) _shm_options+=" --comment --delete-branch --repo -R --account --hostname --json $preview" ;;
            esac ;;
        github-release)
            _shm_subcommands='list view create delete'
            case "$_shm_operation" in
                list) _shm_options+=' --repo -R --exclude-drafts --exclude-prereleases --limit --account --hostname --json' ;;
                view) _shm_options+=' --repo -R --account --hostname --json' ;;
                create) _shm_options+=" --target --title --notes --generate-notes --draft --prerelease --verify-tag --asset --repo -R --account --hostname --json $preview" ;;
                delete) _shm_options+=" --cleanup-tag --repo -R --account --hostname --yes --confirm --json $preview" ;;
            esac ;;
        github-workflow)
            _shm_subcommands='list run'
            case "$_shm_operation" in
                list) _shm_options+=' --all --repo -R --account --hostname --json' ;;
                run) _shm_options+=" --ref --field -f --repo -R --account --hostname --json $preview" ;;
            esac ;;
        github-run)
            _shm_subcommands='list view rerun'
            case "$_shm_operation" in
                list) _shm_options+=' --workflow --branch --status --event --limit --repo -R --account --hostname --json' ;;
                view) _shm_options+=' --repo -R --account --hostname --json' ;;
                rerun) _shm_options+=" --failed-only --debug --repo -R --account --hostname --json $preview" ;;
            esac ;;
        node-version)
            _shm_subcommands='list current available install uninstall use'
            [[ "$_shm_operation" != use ]] || _shm_options+=' --latest' ;;
        node-alias) _shm_subcommands='set remove list' ;;
        nvm-config) _shm_subcommands='root version installed deactivate node-mirror npm-mirror' ;;
        npm-package)
            _shm_subcommands='list update'
            case "$_shm_operation" in
                list) _shm_options+=' --global -g --outdated --json' ;;
                update) _shm_options+=" --global -g $preview" ;;
            esac ;;
        pip-package)
            _shm_subcommands='list update'
            case "$_shm_operation" in
                list) _shm_options+=' --user --state --top-level --json' ;;
                update) _shm_options+=" $preview" ;;
            esac ;;
        uv-package)
            _shm_subcommands='list update'
            case "$_shm_operation" in
                list) _shm_options+=' --outdated --top-level --json' ;;
                update) _shm_options+=" $preview" ;;
            esac ;;
        uv-tool)
            _shm_subcommands='list install update'
            case "$_shm_operation" in
                list) _shm_options+=' --json' ;;
                install|update) _shm_options+=" $preview" ;;
            esac ;;
        dotnet-tool)
            _shm_subcommands='list install update uninstall'
            case "$_shm_operation" in
                list) _shm_options+=' --local --json' ;;
                update) _shm_options+=" --local $preview" ;;
                uninstall) _shm_options+=" $preview" ;;
            esac ;;
        vscode-ext)
            _shm_subcommands='list install uninstall update'
            case "$_shm_operation" in
                list) _shm_options+=' --category --profile --json' ;;
                install) _shm_options+=" --pre-release --profile $preview" ;;
                uninstall) _shm_options+=" $preview" ;;
                update) _shm_options+=" --profile $preview" ;;
            esac ;;
        package-update) _shm_options+=" --provider --exclude-provider --options --confirm --stop-on-failure --json $preview $verbose" ;;
        dotnet-sdk-install) _shm_options+=" --version --channel --quality --architecture --install-dir --add-to-process-path --confirm --json $preview" ;;
        dev-setup)
            _shm_subcommands='check apply'
            case "$_shm_operation" in
                check) _shm_options+=' --json' ;;
                apply) _shm_options+=" --json --force $preview" ;;
            esac ;;
        installed-apps) _shm_options+=' --source --json' ;;
        ado-npm-token) _shm_options+=' --feed --name --force' ;;
        compare-package-version) ;;
        format-duration) _shm_options+=' --milliseconds' ;;
        service-process) _shm_options+=' --json --pid-only' ;;
        terminal-config) _shm_options+=' --json' ;;
        repair-global-json) _shm_options+=" $preview" ;;
        perf-record)
            _shm_subcommands='start stop'
            [[ "$_shm_operation" != start ]] || _shm_options+=" -o $preview" ;;
        start-vscode) _shm_options+=' --profile --reuse-window --diff' ;;
        vscode-chat) _shm_options+=' --mode --add-file' ;;
        in-location|is-elevated|is-ssh-session|reset-terminal) _shm_options='' ;;
        *) _shm_options='' ;;
    esac
    _shm_parse_options="$_shm_options"
    case "$_shm_cmd" in
        start-copilot|copilot-launch-plan)
            _shm_parse_options+=' --prefer-version --enable-reasoning-summaries' ;;
    esac
}

# "text" consumes an argument without guessing arbitrary numbers/names/URLs.
_shm_completion_value() {
    _shm_value=''
    case "$_shm_cmd:$1" in
        dev-tunnel:--protocol)
            if [[ "$_shm_operation" == echo ]]; then _shm_value='enum:http https ssh tcp udp'
            else _shm_value='enum:http https auto'; fi ;;
        dev-tunnel:--scopes) _shm_value='enum:create manage manage:ports host inspect connect' ;;
        dev-tunnel:--output-file) _shm_value='file' ;;
        dev-tunnel:--timeout|dev-tunnel:--port|dev-tunnel:--port-number|dev-tunnel:--interface|dev-tunnel:--description|dev-tunnel:--labels|dev-tunnel:--all-labels|dev-tunnel:--add-labels|dev-tunnel:--remove-labels|dev-tunnel:--expiration|dev-tunnel:--limit|dev-tunnel:--organization|dev-tunnel:--repo|dev-tunnel:--index|dev-tunnel:--size|dev-tunnel:--interval)
            _shm_value=text ;;
        git-worktree-lock:--path|git-worktree-unlock:--path|git-worktree-move:--path) ;;
        git-*:-C|git-*:--path|git-*:--repository-path|git-*:--worktree-path|git-*:--root)
            _shm_value=directory ;;
        git-worktree-new:--kind|git-worktree-new:-k) _shm_value='enum:user feature release' ;;
        git-config-set:--scope) _shm_value='enum:local global system' ;;
        git-stash-restore:--stash) _shm_value=stash ;;
        git-restore:--source) _shm_value=revision ;;
        git-branch-remove:--remote|git-stale-branch:--remote) _shm_value=remote ;;
        git-tag-list:--name) _shm_value=tag ;;
        git-repo-switch:--org) _shm_value='repo-org' ;;
        git-repo-switch:--branch) _shm_value='repo-branch' ;;
        git-repo-switch:--worktree) _shm_value='repo-worktree' ;;
        git-*:--user|git-*:--reason|git-*:--expire|git-*:--jobs|git-*:--organization|git-*:--org|git-*:--name|git-*:--exclude|git-*:--github-account|git-*:--message|git-*:--branch|git-worktree-new:-u)
            _shm_value=text ;;
        copilot-session:--id|start-copilot:--resume-session|copilot-launch-plan:--resume-session)
            _shm_value=session ;;
        copilot-session:--cwd|copilot-session:--working-directory) _shm_value=directory ;;
        copilot-session:--repository|copilot-session:--branch|copilot-session:--summary|copilot-session:--updated-before|copilot-session:--older-than|copilot-session:--first|copilot-session:--limit|copilot-session:--name|copilot-session-maintenance:--keep)
            _shm_value=text ;;
        copilot-mcp:--transport) _shm_value='enum:stdio http sse' ;;
        copilot-mcp:--source) _shm_value='enum:user workspace plugin builtin' ;;
        copilot-mcp:--command) _shm_value=executable ;;
        copilot-mcp:--arg|copilot-mcp:--url|copilot-mcp:--env|copilot-mcp:--header) _shm_value=text ;;
        copilot-mcp:--tools) _shm_value='enum:*' ;;
        copilot-mcp:--timeout) _shm_value=text ;;
        copilot-plugin:--from-github|copilot-plugin:--descriptor-digest|copilot-plugin:--bundle-digest|copilot-plugin:--schema-version)
            _shm_value=text ;;
        copilot-config:--scope) _shm_value='enum:global repo local' ;;
        copilot-skill:--source) _shm_value='enum:project personal plugin custom builtin' ;;
        copilot-instruction:--location) _shm_value='enum:user repository plugin' ;;
        start-copilot:--selector|copilot-launch-plan:--selector|copilot-session:--selector) _shm_value=executable ;;
        start-copilot:--usage-output-file|copilot-launch-plan:--usage-output-file) _shm_value='file' ;;
        start-copilot:--add-dir|copilot-launch-plan:--add-dir|start-copilot:-C|copilot-launch-plan:-C|start-copilot:--change-dir|copilot-launch-plan:--change-dir)
            _shm_value=directory ;;
        start-copilot:--enable-mcp-server|start-copilot:--disable-mcp-server|copilot-launch-plan:--enable-mcp-server|copilot-launch-plan:--disable-mcp-server|start-copilot:--model|copilot-launch-plan:--model|start-copilot:--reasoning-effort|copilot-launch-plan:--reasoning-effort|start-copilot:--agent|copilot-launch-plan:--agent|start-copilot:--mode|copilot-launch-plan:--mode|start-copilot:--context|copilot-launch-plan:--context|start-copilot:--log-level|copilot-launch-plan:--log-level|start-copilot:--output-format|copilot-launch-plan:--output-format|start-copilot:--session-id|copilot-launch-plan:--session-id|start-copilot:--name|copilot-launch-plan:--name)
            _shm_value=text ;;
        start-copilot:--prompt|copilot-launch-plan:--prompt|start-copilot:-p|copilot-launch-plan:-p|start-copilot:--interactive|copilot-launch-plan:--interactive|start-copilot:-i|copilot-launch-plan:-i|start-copilot:--mcp-github-auth|copilot-launch-plan:--mcp-github-auth|start-copilot:--prefer-version|copilot-launch-plan:--prefer-version)
            _shm_value=text ;;
        start-copilot:--auto-tier|copilot-launch-plan:--auto-tier) _shm_value='enum:efficiency balance intelligence' ;;
        start-copilot:--dynamic-retrieval|copilot-launch-plan:--dynamic-retrieval) _shm_value='enum:skills=on skills=off' ;;
        start-copilot:--mouse|copilot-launch-plan:--mouse) _shm_value='enum:on off' ;;
        start-copilot:--sync-session|copilot-launch-plan:--sync-session) _shm_value='enum:on off' ;;
        start-copilot:--decision|copilot-launch-plan:--decision) _shm_value='enum:boolean choice' ;;
        start-copilot:--choice|copilot-launch-plan:--choice) _shm_value=text ;;
        start-copilot:--extension-preload|copilot-launch-plan:--extension-preload) _shm_value='file' ;;
        start-copilot:--additional-mcp-config|copilot-launch-plan:--additional-mcp-config) _shm_value=mcp-config ;;
        tmux-resurrect-copilot-save:--delay|tmux-resurrect-copilot-save:--stagger|tmux-restore-copilot:--session-id|tmux-restore-copilot:--delay)
            _shm_value=text ;;
        tmux-restore-copilot:--mode) _shm_value='enum:start-copilot copilot' ;;
        tmux-restore-copilot:--shell) _shm_value=executable ;;
        github-repo:--visibility) _shm_value='enum:public private internal' ;;
        github-issue:--state|github-milestone:--state) _shm_value='enum:open closed all' ;;
        github-issue:--reason) _shm_value='enum:completed' ;;
        github-pr:--state) _shm_value='enum:open closed merged all' ;;
        github-pr:--method) _shm_value='enum:merge squash rebase' ;;
        github-run:--status) _shm_value='enum:queued completed in_progress requested waiting pending action_required cancelled failure neutral skipped stale startup_failure success timed_out' ;;
        github-release:--asset) _shm_value='file' ;;
        github-*:--repo|github-*:-R|github-*:--account|github-*:--hostname|github-*:--owner|github-*:--limit|github-*:--label|github-*:--assignee|github-*:--author|github-*:--milestone|github-*:--search|github-*:--title|github-*:--body|github-*:--add-label|github-*:--remove-label|github-*:--add-assignee|github-*:--remove-assignee|github-*:--comment|github-*:--description|github-*:--color|github-*:--base|github-*:--head|github-*:--reviewer|github-*:--add-reviewer|github-*:--remove-reviewer|github-*:--subject|github-*:--target|github-*:--notes|github-*:--ref|github-*:--field|github-*:-f|github-*:--workflow|github-*:--branch|github-*:--event)
            _shm_value=text ;;
        package-update:--provider|package-update:--exclude-provider) _shm_value='enum:npm pip dotnet uv vscode psresource copilot rustup cargo apt' ;;
        package-update:--options) _shm_value=text ;;
        pip-package:--state) _shm_value='enum:any outdated uptodate' ;;
        dotnet-sdk-install:--channel) _shm_value='enum:LTS STS' ;;
        dotnet-sdk-install:--quality) _shm_value='enum:daily preview GA' ;;
        dotnet-sdk-install:--architecture) _shm_value='enum:auto amd64 x64 x86 arm64 arm s390x ppc64le riscv64' ;;
        dotnet-sdk-install:--install-dir) _shm_value=directory ;;
        dotnet-sdk-install:--version) _shm_value=text ;;
        installed-apps:--source) _shm_value='enum:dpkg rpm flatpak snap' ;;
        vscode-ext:--category|vscode-ext:--profile|start-vscode:--profile|vscode-chat:--mode|ado-npm-token:--feed|ado-npm-token:--name)
            _shm_value=text ;;
        vscode-chat:--add-file|perf-record:-o) _shm_value='file' ;;
    esac
}

_shm_completion_equals_allowed() {
    case "$_shm_cmd:$1" in
        dev-tunnel:*) _shm_completion_value "$1"; [[ -n "$_shm_value" ]]; return $? ;;
        github-*:--*) _shm_completion_value "$1"; [[ -n "$_shm_value" ]]; return $? ;;
        tmux-resurrect-copilot-save:--delay|tmux-resurrect-copilot-save:--stagger|tmux-restore-copilot:--session-id|tmux-restore-copilot:--mode|tmux-restore-copilot:--delay|tmux-restore-copilot:--shell) return 0 ;;
        start-copilot:--model|copilot-launch-plan:--model|start-copilot:--change-dir|copilot-launch-plan:--change-dir|start-copilot:--prompt|copilot-launch-plan:--prompt|start-copilot:--interactive|copilot-launch-plan:--interactive|start-copilot:--auto-tier|copilot-launch-plan:--auto-tier|start-copilot:--dynamic-retrieval|copilot-launch-plan:--dynamic-retrieval|start-copilot:--mouse|copilot-launch-plan:--mouse|start-copilot:--sync-session|copilot-launch-plan:--sync-session|start-copilot:--decision|copilot-launch-plan:--decision|start-copilot:--choice|copilot-launch-plan:--choice|start-copilot:--extension-preload|copilot-launch-plan:--extension-preload|start-copilot:--additional-mcp-config|copilot-launch-plan:--additional-mcp-config|start-copilot:--mcp-github-auth|copilot-launch-plan:--mcp-github-auth|start-copilot:--prefer-version|copilot-launch-plan:--prefer-version|copilot-mcp:--tools|git-worktree-remove:--delete-branch) return 0 ;;
    esac
    return 1
}

_shm_completion_repeatable() {
    case "$_shm_cmd:$1" in
        dev-tunnel:--labels|dev-tunnel:--all-labels|dev-tunnel:--add-labels|dev-tunnel:--remove-labels|dev-tunnel:--scopes|dev-tunnel:--port-number) return 0 ;;
        github-*:--label|github-*:--assignee|github-*:--reviewer|github-*:--add-label|github-*:--remove-label|github-*:--add-assignee|github-*:--remove-assignee|github-*:--add-reviewer|github-*:--remove-reviewer|github-release:--asset|github-workflow:--field|github-workflow:-f) return 0 ;;
        package-update:--provider|package-update:--exclude-provider|git-worktree-update:--github-account|git-worktree-update-all:--github-account|git-worktree-update-all:--organization|git-worktree-update-all:--name|git-worktree-update-all:--exclude|git-sync:--github-account|copilot-mcp:--arg|copilot-mcp:--env|copilot-mcp:--header|start-copilot:--mcp-github-auth|copilot-launch-plan:--mcp-github-auth|start-copilot:--additional-mcp-config|copilot-launch-plan:--additional-mcp-config|start-copilot:--dynamic-retrieval|copilot-launch-plan:--dynamic-retrieval|start-copilot:--choice|copilot-launch-plan:--choice|start-copilot:--extension-preload|copilot-launch-plan:--extension-preload|start-copilot:--enable-mcp-server|copilot-launch-plan:--enable-mcp-server|start-copilot:--disable-mcp-server|copilot-launch-plan:--disable-mcp-server|start-copilot:--add-dir|copilot-launch-plan:--add-dir) return 0 ;;
    esac
    return 1
}

# Receives argv boundaries from the shell, not a command line to eval.
_shm_completion_prepare() {
    _shm_cmd="${1##*/}"; _shm_cur="$2"; shift 2
    _shm_operation=''; _shm_position=0; _shm_ended=0; _shm_pending=''
    _shm_repo='.'; _shm_target_path=0; _shm_named_target=0; _shm_track=0; _shm_create=0
    _shm_repo_root=''; _shm_repo_root_set=0; _shm_repo_org=''; _shm_repo_name=''
    _shm_repo_has_branch=0; _shm_repo_has_worktree=0
    _shm_equal_prefix=''; _shm_path_prefix=''
    _shm_file_base='.'; _shm_session_filters=(); _shm_session_dir='.'
    _shm_completion_contract
    local arg value
    while [[ $# -gt 0 ]]; do
        arg="$1"; shift
        if [[ "$_shm_ended" == 0 ]]; then
            if [[ "$arg" == -- ]]; then _shm_ended=1; continue; fi
            if [[ "$arg" == --*=* ]] && _shm_completion_equals_allowed "${arg%%=*}"; then
                [[ "$arg" != --delete-branch=* ]] || continue
                value="${arg#*=}"; arg="${arg%%=*}"
                set -- "$value" "$@"
            elif [[ "${1:-}" == = && $# -gt 1 ]] && _shm_completion_equals_allowed "$arg"; then
                # Readline splits supported attached values at the equals sign.
                shift
            fi
            case " $_shm_parse_options " in
                *" $arg "*)
                    _shm_completion_value "$arg"
                    if [[ -n "$_shm_value" ]]; then
                        if [[ $# == 0 ]]; then _shm_pending="$_shm_value"; break; fi
                        value="$1"; shift
                        case "$_shm_cmd:$arg" in
                            git-*:-C|git-*:--repository-path) _shm_repo="$value" ;;
                            git-worktree-switch:--path|git-worktree-remove:--path) _shm_named_target=1 ;;
                            git-*:--path) _shm_repo="$value" ;;
                            git-repo-switch:--root) _shm_repo_root="$value"; _shm_repo_root_set=1 ;;
                            git-repo-switch:--org) _shm_repo_org="$value" ;;
                            git-repo-switch:--branch) _shm_repo_has_branch=1 ;;
                            git-repo-switch:--worktree) _shm_repo_has_worktree=1 ;;
                            copilot-session:--id) ;; # Do not narrow discovery by the ID being completed.
                            copilot-session:--repository|copilot-session:--branch|copilot-session:--cwd|copilot-session:--summary|copilot-session:--updated-before|copilot-session:--older-than)
                                _shm_session_filters+=("$arg" "$value") ;;
                            start-copilot:-C|copilot-launch-plan:-C|start-copilot:--change-dir|copilot-launch-plan:--change-dir)
                                _shm_session_dir="$value" ;;
                        esac
                    else
                        if [[ "$_shm_cmd:$arg" == git-worktree-remove:--delete-branch ]]; then
                            case "${1:-}" in true|false|1|0) shift ;; esac
                        fi
                        case "$arg" in
                            --path) _shm_target_path=1 ;;
                            --track) _shm_track=1 ;;
                            --create|--create-new) _shm_create=1 ;;
                            --all) [[ "$_shm_cmd" != copilot-session ]] || _shm_session_filters+=(--all) ;;
                        esac
                    fi
                    continue ;;
            esac
            # Unknown switches have unknown arity: do not invent an operand.
            [[ "$arg" != -* ]] || { _shm_pending=none; break; }
        fi
        if [[ "$_shm_cmd" == dev-tunnel && -n "$_shm_subcommands" ]]; then
            case " $_shm_subcommands " in
                *" $arg "*)
                    _shm_operation="${_shm_operation:+$_shm_operation/}$arg"
                    _shm_completion_contract ;;
                *) _shm_pending=none; break ;;
            esac
        elif [[ -n "$_shm_subcommands" && -z "$_shm_operation" ]]; then
            _shm_operation="$arg"
            case " $_shm_subcommands " in
                *" $arg "*) _shm_completion_contract ;;
                *) _shm_pending=none; break ;;
            esac
        else
            if [[ "$_shm_cmd" == git-repo-switch && "$_shm_position" == 0 ]]; then
                _shm_repo_name="$arg"
            fi
            _shm_position=$((_shm_position + 1))
            [[ "$_shm_cmd" != git-config-set ]] || _shm_ended=1
        fi
    done
    _shm_kind="$_shm_pending"
    if [[ -z "$_shm_kind" ]]; then
        if [[ "$_shm_ended" == 0 && "$_shm_cur" == -* ]]; then
            _shm_kind=options
            if [[ "$_shm_cur" == --*=* ]] && _shm_completion_equals_allowed "${_shm_cur%%=*}"; then
                arg="${_shm_cur%%=*}"
                if [[ "$arg" == --delete-branch ]]; then _shm_value='enum:true false 1 0'
                else _shm_completion_value "$arg"; fi
                _shm_kind="$_shm_value"
                _shm_equal_prefix="$arg="
                _shm_cur="${_shm_cur#*=}"
            fi
        elif [[ -n "$_shm_subcommands" && ( -z "$_shm_operation" || "$_shm_cmd" == dev-tunnel ) && "$_shm_ended" == 0 ]]; then
            _shm_kind=subcommands
        else
            _shm_completion_operand
        fi
    fi
    if [[ "$_shm_kind" == mcp-config ]]; then
        if [[ "$_shm_cur" == @* ]]; then
            _shm_kind='file'; _shm_path_prefix='@'; _shm_cur="${_shm_cur#@}"
            if [[ "$_shm_cur" == \~/* ]]; then
                _shm_file_base="${COPILOT_HOME:-$HOME/.copilot}"
                _shm_path_prefix='@~/'; _shm_cur="${_shm_cur#\~/}"
            fi
        else
            _shm_kind=none
        fi
    fi
    [[ "$_shm_cmd" != git-restore ]] || _shm_file_base="$_shm_repo"
    case "$_shm_kind" in
        file|directory|executable)
            if [[ -z "$_shm_path_prefix" && "$_shm_cur" == \~/* ]]; then
                _shm_file_base="$HOME"; _shm_path_prefix=\~/; _shm_cur="${_shm_cur#\~/}"
            fi ;;
    esac
    return 0
}

_shm_completion_operand() {
    _shm_kind=none
    case "$_shm_cmd" in
        git-worktree-add) [[ "$_shm_position" != 0 ]] || _shm_kind=available-branch ;;
        git-worktree-switch|git-worktree-remove|git-worktree-lock|git-worktree-unlock)
            if [[ "$_shm_position" == 0 && "$_shm_named_target" == 0 ]]; then
                if [[ "$_shm_target_path" == 1 ]]; then _shm_kind=directory
                else _shm_kind=worktree-branch; fi
            fi ;;
        git-worktree-move)
            case "$_shm_position:$_shm_target_path" in
                0:0) _shm_kind=worktree-branch ;;
                0:1|1:*) _shm_kind=directory ;;
            esac ;;
        git-worktree-repair|git-status-segment) _shm_kind=directory ;;
        git-branch-switch)
            if [[ "$_shm_position" == 0 && "$_shm_create" == 0 ]]; then
                if [[ "$_shm_track" == 1 ]]; then _shm_kind=remote-branch
                else _shm_kind=branch; fi
            fi ;;
        git-branch-remove) [[ "$_shm_position" != 0 ]] || _shm_kind=branch ;;
        git-worktree-path) [[ "$_shm_position" != 0 ]] || _shm_kind=worktree-branch ;;
        git-tag-list) _shm_kind=tag ;;
        git-sync) [[ "$_shm_position" != 0 ]] || _shm_kind=remote ;;
        git-repo-switch) [[ "$_shm_position" != 0 ]] || _shm_kind='repo-name' ;;
        git-restore|start-vscode) _shm_kind='file' ;;
        tmux-resurrect-copilot-save) [[ "$_shm_position" != 0 ]] || _shm_kind='file' ;;
        copilot-session)
            case "$_shm_operation:$_shm_position" in
                resume:0|rename:0|remove:*) _shm_kind=session ;;
                import:0) _shm_kind='file' ;;
            esac ;;
        copilot-session-maintenance)
            case "$_shm_operation:$_shm_position" in
                repair-events:0|compress:0|merge:*) _shm_kind=session ;;
            esac ;;
        copilot-skill)
            [[ "$_shm_operation:$_shm_position" != add:0 ]] || _shm_kind='file' ;;
        dev-setup) [[ "$_shm_position" != 0 ]] || _shm_kind='file' ;;
        vscode-ext) [[ "$_shm_operation:$_shm_position" != install:0 ]] || _shm_kind='file' ;;
        in-location) [[ "$_shm_position" != 0 ]] || _shm_kind=directory ;;
    esac
}

# Complete selectors can follow the cursor too. Only parse supported options;
# skip their values as literal argv, and stop at a passthrough terminator.
_shm_completion_apply_suffix() {
    [[ "$_shm_ended" == 0 ]] || return 0
    local arg value
    while [[ $# -gt 0 ]]; do
        arg="$1"; shift
        [[ "$arg" != -- ]] || break
        if [[ "$arg" == --*=* ]] && _shm_completion_equals_allowed "${arg%%=*}"; then
            [[ "$arg" != --delete-branch=* ]] || continue
            value="${arg#*=}"; arg="${arg%%=*}"
            set -- "$value" "$@"
        elif [[ "${1:-}" == = && $# -gt 1 ]] && _shm_completion_equals_allowed "$arg"; then
            shift
        fi
        case " $_shm_parse_options " in
            *" $arg "*)
                _shm_completion_value "$arg"
                if [[ -n "$_shm_value" ]]; then
                    [[ $# -gt 0 ]] || break
                    value="$1"; shift
                    case "$_shm_cmd:$arg" in
                        git-*:-C|git-*:--repository-path) _shm_repo="$value" ;;
                        git-worktree-switch:--path|git-worktree-remove:--path) _shm_named_target=1 ;;
                        git-*:--path) _shm_repo="$value" ;;
                        git-repo-switch:--root) _shm_repo_root="$value"; _shm_repo_root_set=1 ;;
                        git-repo-switch:--org) _shm_repo_org="$value" ;;
                        git-repo-switch:--branch) _shm_repo_has_branch=1 ;;
                        git-repo-switch:--worktree) _shm_repo_has_worktree=1 ;;
                        copilot-session:--repository|copilot-session:--branch|copilot-session:--cwd|copilot-session:--summary|copilot-session:--updated-before|copilot-session:--older-than)
                            _shm_session_filters+=("$arg" "$value") ;;
                        start-copilot:-C|copilot-launch-plan:-C|start-copilot:--change-dir|copilot-launch-plan:--change-dir)
                            _shm_session_dir="$value" ;;
                    esac
                else
                    case "$arg" in
                        --path) _shm_target_path=1 ;;
                        --track) _shm_track=1 ;;
                        --create|--create-new) _shm_create=1 ;;
                        --all) [[ "$_shm_cmd" != copilot-session ]] || _shm_session_filters+=(--all) ;;
                    esac
                fi ;;
            *)
                if [[ "$_shm_cmd" == git-repo-switch && -z "$_shm_repo_name" && "$arg" != -* ]]; then
                    _shm_repo_name="$arg"
                fi ;;
        esac
    done
    if [[ "$_shm_cmd" == git-restore && -z "$_shm_path_prefix" ]]; then
        _shm_file_base="$_shm_repo"
    fi
    if [[ -z "$_shm_pending" && -z "$_shm_equal_prefix" ]]; then
        case "$_shm_kind" in
            available-branch|worktree-branch|branch|remote-branch|file|directory|none)
                _shm_completion_operand ;;
        esac
    fi
    return 0
}

_shm_completion_git_repository() {
    [[ -n "$_shm_repo" && -d "$_shm_repo" ]] || return 1
    GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1 git -C "$_shm_repo" rev-parse --git-dir >/dev/null 2>&1 || return 1
    printf '%s\n' "$_shm_repo"
}

_shm_completion_git_candidates() {
    local repo output
    repo="$(_shm_completion_git_repository)" || return 0
    case "$_shm_kind" in
        available-branch)
            output="$(GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1 git -C "$repo" for-each-ref \
                --format='%(if)%(worktreepath)%(then)%(else)%(refname:strip=2)%(end)' refs/heads/ 2>/dev/null)" || return 0
            [[ -z "$output" ]] || printf '%s\n' "$output" ;;
        worktree-branch)
            command -v jq >/dev/null 2>&1 || return 0
            output="$("$_SHM_COMPLETION_ROOT/bin/git-worktree-list" -C "$repo" --json 2>/dev/null)" || return 0
            output="$(printf '%s\n' "$output" | jq -r '
                .[] | select(.bare != true) | .branch |
                select(type == "string" and length > 0 and
                    . != "(detached)" and . != "(bare)")' 2>/dev/null)" || return 0
            [[ -z "$output" ]] || printf '%s\n' "$output" ;;
        branch|remote-branch|revision|tag)
            local refs=() format='%(refname:strip=2)'
            case "$_shm_kind" in
                branch) refs=(refs/heads/) ;;
                remote-branch) refs=(refs/remotes/) ;;
                revision) refs=(refs/heads/ refs/remotes/ refs/tags/); format='%(refname)' ;;
                tag) refs=(refs/tags/) ;;
            esac
            output="$(GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1 git -C "$repo" for-each-ref \
                "--format=$format" "${refs[@]}" 2>/dev/null)" || return 0
            [[ -z "$output" ]] || printf '%s\n' "$output" ;;
        remote)
            output="$(git -C "$repo" remote 2>/dev/null)" || return 0
            [[ -z "$output" ]] || printf '%s\n' "$output" ;;
        stash)
            output="$(GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1 git -C "$repo" stash list \
                --format='%gd' 2>/dev/null)" || return 0
            [[ -z "$output" ]] || printf '%s\n' "$output" ;;
    esac
    return 0
}

_shm_completion_session_candidates() {
    command -v jq >/dev/null 2>&1 || return 0
    [[ -n "$_shm_session_dir" && -d "$_shm_session_dir" ]] || return 0
    local output filters=("${_shm_session_filters[@]}")
    # select is explicitly global; other operations follow canonical list scope.
    [[ "$_shm_cmd:$_shm_operation" != copilot-session:select ]] || filters+=(--all)
    output="$(cd -- "$_shm_session_dir" &&
        "$_SHM_COMPLETION_ROOT/bin/copilot-session" list --json "${filters[@]}" 2>/dev/null)" || return 0
    output="$(printf '%s\n' "$output" | jq -r '
        if type != "array" then empty else
        .[] | .id | select(type == "string" and length > 0 and
            (explode | all(. >= 32 and . != 127))) end' 2>/dev/null)" || return 0
    [[ -z "$output" ]] || printf '%s\n' "$output"
    return 0
}

_shm_completion_local_repo_segment_ok() {
    [[ -n "$1" && "$1" != '.' && "$1" != '..' && "$1" != */* && "$1" != *\\* ]]
}

_shm_completion_local_repo_trees() {
    local container="$1" kind="$2" cur="$3"
    local queue="$container"$'\n' dir next_queue dotgit inside head_ref head_rc branch entry rel
    while [[ -n "$queue" ]]; do
        next_queue=''
        while IFS= read -r dir; do
            [[ -n "$dir" ]] || continue
            dotgit="$dir/.git"
            if [[ -d "$dotgit" || -f "$dotgit" || -L "$dotgit" ]]; then
                inside="$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR \
                    -u GIT_INDEX_FILE -u GIT_OBJECT_DIRECTORY \
                    -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_NAMESPACE \
                    -u GIT_CEILING_DIRECTORIES -u GIT_DISCOVERY_ACROSS_FILESYSTEM \
                    GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1 \
                    git -C "$dir" rev-parse --is-inside-work-tree --show-prefix 2>/dev/null && printf 'x')" || inside=''
                if [[ "$inside" == $'true\n\nx' ]]; then
                    head_rc=0
                    head_ref="$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR \
                        -u GIT_INDEX_FILE -u GIT_OBJECT_DIRECTORY \
                        -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_NAMESPACE \
                        -u GIT_CEILING_DIRECTORIES -u GIT_DISCOVERY_ACROSS_FILESYSTEM \
                        GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1 \
                        git -C "$dir" symbolic-ref --quiet HEAD 2>/dev/null)" || head_rc=$?
                    if [[ "$head_rc" == 0 || "$head_rc" == 1 ]]; then
                        if [[ "$kind" == repo-branch ]]; then
                            if [[ "$head_rc" == 0 && "$head_ref" == refs/heads/* ]]; then
                                branch="${head_ref#refs/heads/}"
                                printf '%s\n' "$branch"
                            fi
                        else
                            if [[ "$cur" == /* ]]; then
                                printf '%s\n' "$dir"
                            elif [[ "$dir" == "$container" ]]; then
                                printf '.\n'
                            else
                                rel="${dir#"$container"/}"
                                if [[ "$cur" == ./* ]]; then
                                    printf './%s\n' "$rel"
                                else
                                    printf '%s\n' "$rel"
                                fi
                            fi
                        fi
                    fi
                fi
                continue
            fi
            if [[ -f "$dir/HEAD" && -d "$dir/objects" ]]; then
                continue
            fi
            while IFS= read -r -d '' entry; do
                entry="${entry#./}"
                [[ -n "$entry" ]] || continue
                next_queue+="$dir/$entry"$'\n'
            done < <(cd -- "$dir" 2>/dev/null && find . -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)
        done <<< "$queue"
        queue="$next_queue"
    done
}

_shm_completion_local_repo_candidates() {
    local root entry owner repo_entry name org container='' match_count=0
    if [[ "$_shm_repo_root_set" == 1 ]]; then
        root="$_shm_repo_root"
    else
        root="${SOURCE_REPOS:-}"
    fi
    [[ -n "$root" && -d "$root" ]] || return 0
    root="$(cd -- "$root" 2>/dev/null && pwd -P)" || return 0

    case "$_shm_kind" in
        repo-org)
            while IFS= read -r -d '' entry; do
                entry="${entry#./}"
                [[ -n "$entry" && "$entry" != '.git' ]] || continue
                printf '%s\n' "$entry"
            done < <(cd -- "$root" 2>/dev/null && find . -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null) | LC_ALL=C sort -u ;;
        repo-name)
            if [[ "$_shm_cur" == */* ]]; then
                org="${_shm_cur%%/*}"
                local rest="${_shm_cur#*/}"
                [[ -z "$_shm_repo_org" && "$rest" != */* ]] || return 0
                _shm_completion_local_repo_segment_ok "$org" || return 0
                [[ -d "$root/$org" && ! -L "$root/$org" && "$org" != '.git' ]] || return 0
                while IFS= read -r -d '' repo_entry; do
                    repo_entry="${repo_entry#./}"
                    [[ -n "$repo_entry" && "$repo_entry" != '.git' ]] || continue
                    printf '%s/%s\n' "$org" "$repo_entry"
                done < <(cd -- "$root/$org" 2>/dev/null && find . -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null) | LC_ALL=C sort -u
            else
                while IFS= read -r -d '' owner; do
                    owner="${owner#./}"
                    [[ -n "$owner" && "$owner" != '.git' ]] || continue
                    [[ -z "$_shm_repo_org" || "$owner" == "$_shm_repo_org" ]] || continue
                    while IFS= read -r -d '' repo_entry; do
                        repo_entry="${repo_entry#./}"
                        [[ -n "$repo_entry" && "$repo_entry" != '.git' ]] || continue
                        printf '%s\n' "$repo_entry"
                    done < <(cd -- "$root/$owner" 2>/dev/null && find . -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)
                done < <(cd -- "$root" 2>/dev/null && find . -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null) | LC_ALL=C sort -u
            fi ;;
        repo-branch|repo-worktree)
            if [[ "$_shm_kind" == repo-branch && "$_shm_repo_has_worktree" == 1 ]]; then return 0; fi
            if [[ "$_shm_kind" == repo-worktree && "$_shm_repo_has_branch" == 1 ]]; then return 0; fi
            [[ -n "$_shm_repo_name" ]] || return 0
            name="$_shm_repo_name"
            org="$_shm_repo_org"
            if [[ "$name" == */* ]]; then
                local left="${name%%/*}" right="${name#*/}"
                [[ -z "$org" && "$right" != */* ]] || return 0
                org="$left"; name="$right"
            fi
            _shm_completion_local_repo_segment_ok "$name" || return 0
            if [[ -n "$org" ]]; then
                _shm_completion_local_repo_segment_ok "$org" || return 0
            fi
            while IFS= read -r -d '' owner; do
                owner="${owner#./}"
                [[ -n "$owner" && "$owner" != '.git' ]] || continue
                [[ -z "$org" || "$owner" == "$org" ]] || continue
                while IFS= read -r -d '' repo_entry; do
                    repo_entry="${repo_entry#./}"
                    [[ "$repo_entry" == "$name" ]] || continue
                    container="$root/$owner/$repo_entry"
                    match_count=$((match_count + 1))
                done < <(cd -- "$root/$owner" 2>/dev/null && find . -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)
            done < <(cd -- "$root" 2>/dev/null && find . -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)
            [[ "$match_count" == 1 && -n "$container" ]] || return 0
            _shm_completion_local_repo_trees "$container" "$_shm_kind" "$_shm_cur" | LC_ALL=C sort -u ;;
    esac
    return 0
}

_shm_completion_candidates() {
    case "$_shm_kind" in
        options) printf '%s\n' "$_shm_options" | tr ' ' '\n' ;;
        subcommands) printf '%s\n' "$_shm_subcommands" | tr ' ' '\n' ;;
        enum:*) printf '%s\n' "${_shm_kind#enum:}" | tr ' ' '\n' ;;
        available-branch|worktree-branch|branch|remote-branch|revision|remote|tag|stash) _shm_completion_git_candidates ;;
        repo-org|repo-name|repo-branch|repo-worktree) _shm_completion_local_repo_candidates ;;
        session) _shm_completion_session_candidates ;;
    esac
    return 0
}
