vim9script

export const PluginRoot: string = fnamemodify(resolve(expand('<script>:p')), ':h:h')
export const DataDir: string = PluginRoot .. '/data'
export const TmpDir: string = PluginRoot .. '/tmp'
export const SignName: string = 'JsonSchemaValidateError'
export const SignGroup: string = 'jsonschema_validate'
export const QfTitle: string = 'jsonschema validate'

var running: dict<dict<any>> = {}

def Info(msg: string)
    echomsg 'jsonschema: ' .. msg
enddef

def Warn(msg: string)
    echohl WarningMsg
    echomsg 'jsonschema: ' .. msg
    echohl None
enddef

def Error(msg: string)
    echohl ErrorMsg
    echomsg 'jsonschema: ' .. msg
    echohl None
enddef

def JsonSchemaExecutable(): string
    if exists("g:jsonschema_validate_executable")
        return g:jsonschema_validate_executable
    else
        throw "jsonschema cannot be validated"
    endif
enddef

def Run(cmd: list<string>): string
    return system(join(mapnew(cmd, (_, arg) => shellescape(arg)), ' '))
enddef

def RunValidator(args: list<string>): string
    let exe = JsonSchemaExecutable()
    let cmd = [exe]
    extend(cmd, args)
    return Run(cmd)
enddef

def EnsureDir(path: string)
    if !isdirectory(path)
        mkdir(path, 'p')
    endif
enddef

export def DataFiles(): list<string>
    if !isdirectory(DataDir)
        return []
    endif
    return readdir(DataDir)->filter((_, n) => n !~ '^\.' && filereadable(DataDir .. '/' .. n))
enddef

export def CompleteSchema(argLead: string, cmdLine: string, cursorPos: number): list<string>
    if argLead =~ '[/\\]' || argLead =~ '^[~$.]'
        return getcompletion(argLead, 'file')
    endif
    return DataFiles()->filter((_, n) => stridx(n, argLead) == 0)
enddef

def ResolveSchema(arg: string): string
    var raw = arg =~ '^[~$]' ? expand(arg) : arg
    var localPath = fnamemodify(raw, ':p')
    var dataPath = DataDir .. '/' .. arg
    if arg =~ '[/\\]' || arg =~ '^[~$.]'
        if filereadable(localPath)
            return localPath
        endif
        return filereadable(dataPath) ? dataPath : ''
    endif
    if filereadable(dataPath)
        return dataPath
    endif
    return filereadable(localPath) ? localPath : ''
enddef

export def ForBuffer(arg: string)
    var name = trim(arg)
    if name == ''
        Error('JsonSchemaForBuffer needs a schema file name')
        return
    endif
    if filereadable(name)
        b:jsonSchema = name
        return
    else
        var path = ResolveSchema(name)
        if path == ''
            Error('no readable schema named ' .. name)
            return
        endif
        b:jsonSchema = path
    endif
enddef

def SchemaNameFromUrl(url: string): string
    var path = substitute(url, '#.*$', '', '')
    path = substitute(path, '?.*$', '', '')
    path = substitute(path, '^\a\+://[^/]*', '', '')
    path = substitute(path, '/\+$', '', '')
    if path == ''
        return ''
    endif
    return fnamemodify(path, ':t')
enddef

def SchemaProblem(path: string): string
    var output = RunValidator(['metaschema', path])
    if v:shell_error == 0
        return ''
    endif
    var detail = split(output, '\n')->filter((_, l) => trim(l) != '')
    if empty(detail)
        return printf('%s metaschema exited with %d', JsonSchemaExecutable(), v:shell_error)
    endif
    return trim(detail[0])
enddef

export def Download(url: string)
    var target = trim(url)
    if target !~ '^\a\+://'
        Error('JsonSchemaDownload needs a URL')
        return
    endif
    var name = SchemaNameFromUrl(target)
    if name == ''
        Error('cannot derive a file name from ' .. target)
        return
    endif
    if !executable('curl')
        Error('curl was not found in $PATH')
        return
    endif

    EnsureDir(DataDir)
    EnsureDir(TmpDir)

    var finalPath = DataDir .. '/' .. name
    if filereadable(finalPath)
        Error(name .. ' already exists in ' .. DataDir)
        return
    endif

    var tmpPath = printf('%s/%s.%d.download', TmpDir, name, getpid())
    var curlOutput = Run(['curl', '-fsSL', '-o', tmpPath, target])
    if v:shell_error != 0
        delete(tmpPath)
        Error('curl failed: ' .. trim(curlOutput))
        return
    endif

    var problem = SchemaProblem(tmpPath)
    if problem != ''
        delete(tmpPath)
        Error(name .. ' is not a valid JSON schema: ' .. problem)
        return
    endif

    if rename(tmpPath, finalPath) != 0
        delete(tmpPath)
        Error('could not move ' .. name .. ' into ' .. DataDir)
        return
    endif

    Info('downloaded ' .. name .. ' into ' .. DataDir)
enddef

export def ParseOutput(lines: list<string>): list<dict<any>>
    var items: list<dict<any>> = []
    var message = ''
    for line in lines
        var text = trim(line)
        if text == ''
            continue
        endif
        var location = matchlist(text, '^at instance location "\(.*\)" (line \(\d\+\), column \(\d\+\))')
        if !empty(location)
            if message != ''
                items->add({
                    lnum: str2nr(location[2]),
                    col: str2nr(location[3]),
                    type: 'E',
                    text: printf('%s (instance "%s")', message, location[1]),
                })
                message = ''
            endif
            continue
        endif
        var evaluated = matchlist(text, '^at evaluate path "\(.*\)"')
        if !empty(evaluated)
            if !empty(items)
                items[-1].text = printf('%s (schema "%s")', items[-1].text, evaluated[1])
            endif
            continue
        endif
        if text =~ '^error:'
            continue
        endif
        message = text
    endfor
    return items
enddef

def OurQuickfix(): bool
    return get(getqflist({title: 1}), 'title', '') == QfTitle
enddef

def SetQuickfix(items: list<dict<any>>)
    setqflist([], OurQuickfix() ? 'r' : ' ', {title: QfTitle, items: items})
enddef

def PlaceSigns(bufnr: number, items: list<dict<any>>)
    var placements: list<dict<any>> = []
    var seen: dict<bool> = {}
    for item in items
        var lnum = max([1, item.lnum])
        if seen->has_key(string(lnum))
            continue
        endif
        seen[string(lnum)] = true
        placements->add({
            buffer: bufnr,
            group: SignGroup,
            name: SignName,
            lnum: lnum,
            priority: 20,
        })
    endfor
    if !empty(placements)
        sign_placelist(placements)
    endif
enddef

def UpdateBufferFeedback(bufnr: number, lines: list<string>, status: number)
    var items = ParseOutput(lines)
    for item in items
        item.bufnr = bufnr
    endfor
    sign_unplace(SignGroup, {buffer: bufnr})
    if empty(items)
        if OurQuickfix()
            setqflist([], 'r', {title: QfTitle, items: []})
        endif
        if status == 0
            Info('valid')
        else
            var detail = lines->copy()->filter((_, l) => trim(l) != '')
            Warn(empty(detail) ? printf('validation exited with %d', status) : trim(detail[0]))
        endif
        return
    endif
    SetQuickfix(items)
    PlaceSigns(bufnr, items)
    Warn(printf('%d validation error%s, see :copen', len(items), len(items) == 1 ? '' : 's'))
enddef

def OnExit(state: dict<any>, status: number)
    var key = string(state.bufnr)
    if running->has_key(key) && running[key] is state
        remove(running, key)
    endif
    var lines = filereadable(state.outPath) ? readfile(state.outPath) : []
    delete(state.outPath)
    if !bufexists(state.bufnr)
        return
    endif
    if getbufvar(state.bufnr, 'changedtick', -1) != state.tick
        return
    endif
    UpdateBufferFeedback(state.bufnr, lines, status)
enddef

export def ValidateBuffer(bufnr: number)
    var schemaPath = getbufvar(bufnr, 'jsonSchema', '')
    if type(schemaPath) != v:t_string || schemaPath == ''
        return
    endif
    if !filereadable(schemaPath)
        Error('schema file is missing: ' .. schemaPath)
        return
    endif
    var bufPath = fnamemodify(bufname(bufnr), ':p')
    if bufPath == '' || !filereadable(bufPath)
        return
    endif

    var key = string(bufnr)
    if running->has_key(key)
        if job_status(running[key].job) == 'run'
            job_stop(running[key].job)
        endif
        remove(running, key)
    endif

    EnsureDir(TmpDir)
    var outPath = printf('%s/validate.%d.out', TmpDir, bufnr)
    delete(outPath)

    var state: dict<any> = {
        bufnr: bufnr,
        tick: getbufvar(bufnr, 'changedtick', -1),
        outPath: outPath,
        job: null_job,
    }
    state.job = job_start([JsonSchemaExecutable(), 'validate', schemaPath, bufPath], {
        in_io: 'null',
        out_io: 'file',
        out_name: outPath,
        err_io: 'out',
        exit_cb: (_, status: number) => OnExit(state, status),
    })

    if job_status(state.job) == 'fail'
        Error('could not run ' .. JsonSchemaExecutable())
        return
    endif

    running[key] = state
enddef

export def Setup()
    if empty(sign_getdefined(SignName))
        sign_define(SignName, {text: '>>', texthl: 'ErrorMsg'})
    endif

    if exists("g:jsonschema_validate_executable")
        if !executable(g:jsonschema_validate_executable)
            Error("g:jsonschema_validate_executable is set to a non-executable path: " .. g:jsonschema_validate_executable)
        endif
    else
        if executable("jsonschema")
            g:jsonschema_validate_executable = "jsonschema"
        else
            Warn("Program not found on PATH: jsonschema")
        endif
    endif
enddef

def g:JsonSchemaValidateForBuffer(arg: string)
    ForBuffer(arg)
enddef

def g:JsonSchemaValidateDownload(url: string)
    Download(url)
enddef

def g:JsonSchemaValidateComplete(argLead: string, cmdLine: string, cursorPos: number): list<string>
    return CompleteSchema(argLead, cmdLine, cursorPos)
enddef

def g:JsonSchemaValidateOnWrite()
    ValidateBuffer(bufnr('%'))
enddef
