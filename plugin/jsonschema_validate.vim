vim9script

if exists('g:loaded_jsonschema_validate')
    finish
endif
g:loaded_jsonschema_validate = 1

import '../import/jsonschema_core.vim' as core

core.Setup()

command! -nargs=1 -complete=customlist,g:JsonSchemaValidateComplete JsonSchemaForBuffer call g:JsonSchemaValidateForBuffer(<q-args>)
command! -nargs=1 JsonSchemaDownload call g:JsonSchemaValidateDownload(<q-args>)

augroup jsonschema_validate
    autocmd!
    autocmd BufWritePost * call g:JsonSchemaValidateOnWrite()
augroup END
