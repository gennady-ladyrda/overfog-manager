module("luci.controller.overfog-manager", package.seeall)

function index()
    local fs = require "nixio.fs"
    if not fs.access("/usr/bin/overfogctl") then
        return
    end

    entry({"admin", "services", "overfog-manager"}, firstchild(),
        _("Overfog Manager"), 65).dependent = false
    entry({"admin", "services", "overfog-manager", "overview"},
        call("action_overview"), _("Overview"), 10).leaf = true
end

function action_overview()
    local http = require "luci.http"
    local sys = require "luci.sys"
    local util = require "luci.util"
    local fs = require "nixio.fs"
    local jsonc = require "luci.jsonc"
    local dispatcher = require "luci.dispatcher"

    local action
    local action_output = ""
    local upload_dir, upload_path
    local upload_file
    local upload_received = false
    local upload_ok = true
    local session_token = dispatcher.context.authsession or ""
    local operation_name = "request"
    local operation_success = false

    local operation_reason
    local reasons = {
        busy = "Another operation is running. Try again after it completes.",
        duplicate = "A profile with this name already exists.",
        invalid = "The profile or candidate configuration failed validation.",
        runtime = "The configuration failed its runtime checks. Inspect the active profile and diagnostics.",
        upload = "No complete import file was received.",
        session = "The form session expired. Reload the page and try again."
    }
    local exit_reasons = {[20] = "busy", [21] = "duplicate", [22] = "invalid", [23] = "runtime"}

    local function run_operation(command)
        local status = sys.call(command .. " >/dev/null 2>&1")
        operation_success = status == 0
        operation_reason = exit_reasons[status]
    end

    local function open_upload()
        if not upload_dir then
            upload_dir = sys.exec("mktemp -d /tmp/overfog-luci.XXXXXX 2>/dev/null")
                :match("^(/tmp/overfog%-luci%.[%w]+)%s*$")
            if upload_dir then upload_path = upload_dir .. "/profile.json" end
        end
        if upload_path then return io.open(upload_path, "w") end
    end

    if http.getenv("REQUEST_METHOD") == "POST" then
        http.setfilehandler(function(meta, chunk, eof)
            if meta and meta.name == "happ_file" and meta.file and meta.file ~= "" then
                upload_received = true
                if not upload_ok then return end
                upload_file = upload_file or open_upload()
                upload_ok = upload_file ~= nil
                if chunk and upload_file and not upload_file:write(chunk) then
                    upload_ok = false
                end
                if eof and upload_file then
                    if not upload_file:close() then upload_ok = false end
                    upload_file = nil
                end
            end
        end)

        if session_token == "" or http.formvalue("token") ~= session_token then
            operation_reason = "session"
        else
            action = http.formvalue("action")
            local known_actions = {
                test = true, switch = true, ["profile-delete"] = true,
                rollback = true, ["watchdog-move"] = true,
                ["watchdog-remove"] = true, ["watchdog-add"] = true,
                ["watchdog-configure"] = true, import = true
            }
            if known_actions[action] then
                operation_name = action
            end

        if action == "test" then
            local profile = http.formvalue("profile") or ""
            if profile ~= "" then
                run_operation("/usr/bin/overfogctl test " .. util.shellquote(profile))
            end
        elseif action == "switch" then
            local profile = http.formvalue("profile") or ""
            if http.formvalue("confirm") == "1" and profile ~= "" then
                run_operation("/usr/bin/overfogctl switch " .. util.shellquote(profile))
            end
        elseif action == "profile-delete" then
            local profile = http.formvalue("profile") or ""
            if http.formvalue("confirm") == "1" and profile ~= "" then
                run_operation("/usr/bin/overfogctl profile-delete " ..
                    util.shellquote(profile) .. " --purge-backups")
            end
        elseif action == "rollback" then
            if http.formvalue("confirm") == "1" then
                run_operation("/usr/bin/overfogctl rollback")
            end
        elseif action == "watchdog-move" then
            local profile = http.formvalue("profile") or ""
            local direction = http.formvalue("direction") or ""
            if profile ~= "" and (direction == "up" or direction == "down") then
                run_operation("/usr/bin/overfogctl watchdog profile-move " ..
                    util.shellquote(profile) .. " " .. util.shellquote(direction))
            end
        elseif action == "watchdog-remove" then
            local profile = http.formvalue("profile") or ""
            if profile ~= "" then
                run_operation("/usr/bin/overfogctl watchdog profile-remove " ..
                    util.shellquote(profile))
            end
        elseif action == "watchdog-add" then
            local profile = http.formvalue("profile") or ""
            if profile ~= "" then
                run_operation("/usr/bin/overfogctl watchdog profile-add " ..
                    util.shellquote(profile))
            end
        elseif action == "watchdog-configure" then
            local enabled = http.formvalue("watchdog_enabled") or "0"
            local interval = http.formvalue("watchdog_interval") or ""
            local threshold = http.formvalue("watchdog_threshold") or ""
            local cooldown = http.formvalue("watchdog_cooldown") or ""
            run_operation("/usr/bin/overfogctl watchdog configure " ..
                util.shellquote(enabled) .. " " .. util.shellquote(interval) .. " " ..
                util.shellquote(threshold) .. " " .. util.shellquote(cooldown))
        elseif action == "import" then
            local country = http.formvalue("country") or ""
            local pasted_json = http.formvalue("happ_json") or ""
            if upload_file then
                upload_ok = false
            end
            if not upload_received and pasted_json ~= "" then
                local pasted_file = open_upload()
                upload_ok = pasted_file ~= nil
                if pasted_file then
                    local wrote = pasted_file:write(pasted_json)
                    local closed = pasted_file:close()
                    upload_ok = wrote ~= nil and closed ~= nil
                end
            end
            if upload_ok and upload_path then
                local country_arg = ""
                if country ~= "" then
                    country_arg = " --country " .. util.shellquote(country)
                end
                run_operation("/usr/bin/overfogctl import " .. util.shellquote(upload_path) .. country_arg)
            else
                operation_reason = "upload"
            end
        end
        end

        if upload_file then
            upload_file:close()
        end
        if upload_path then fs.unlink(upload_path) end
        if upload_dir then fs.rmdir(upload_dir) end
        local reason_query = operation_reason and ("&reason=" .. operation_reason) or ""
        http.redirect(dispatcher.build_url("admin", "services", "overfog-manager", "overview") ..
            "?operation=" .. operation_name .. "&result=" ..
            (operation_success and "ok" or "failed") .. reason_query)
        return
    end

    if http.formvalue("result") == "ok" then
        action_output = "Operation completed successfully. Refreshing this page will not repeat the request."
    elseif http.formvalue("result") == "failed" then
        action_output = reasons[http.formvalue("reason")] or
            "Operation did not complete. The current router state is shown below."
    end

    local doctor = sys.exec("/usr/bin/overfogctl doctor --json 2>/dev/null")
    local profiles = sys.exec("/usr/bin/overfogctl list --json 2>/dev/null")
    local watchdog_profiles_json = sys.exec("/usr/bin/overfogctl watchdog profiles --json 2>/dev/null")
    local watchdog_config_json = sys.exec("/usr/bin/overfogctl watchdog config 2>/dev/null")
    local all_profiles = jsonc.parse(profiles) or {}
    local ordered_profiles = jsonc.parse(watchdog_profiles_json) or {}
    local ordered = {}
    for _, item in ipairs(ordered_profiles) do
        ordered[item.name] = true
    end
    local available_profiles = {}
    for _, item in ipairs(all_profiles) do
        if item.name and not ordered[item.name] then
            table.insert(available_profiles, item)
        end
    end
    http.prepare_content("text/html")
    luci.template.render("overfog-manager/overview", {
        doctor_json = doctor,
        profiles_json = profiles,
        watchdog_profiles = ordered_profiles,
        available_watchdog_profiles = available_profiles,
        watchdog_config = jsonc.parse(watchdog_config_json) or {},
        doctor = jsonc.parse(doctor) or {},
        profile_list = all_profiles,
        form_token = session_token,
        action_output = action_output
    })
end
