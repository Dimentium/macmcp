Исправить некорректный JSON при получении 25 писем через MacMCP

> Приложение ChatGPT сообщило о сбое при проверке почты: при запросе 25 писем MacMCP возвращает некорректный JSON. Уменьшение размера страницы до пяти писем устранило эту ошибку, однако затем был исчерпан лимит вызовов инструментов.Чтение содержимого потенциально важных писем не выполнено. Проверка не считается успешной.
Context: Сбой проверки почты через ChatGPT и MacMCP.
Воспроизвести ошибку, проверить формирование и передачу JSON в MacMCP и mail-mcp. Установить причину, исправить её и добавить регрессионные тесты. Проверить получение 25 писем без уменьшения страницы и возможность последующего чтения важных писем в пределах лимита вызовов.

## Criteria

This Request has no Draft and no Spec: it went straight to this Ticket. Before you change code, write the Done criteria you work to, from the text above, in `## Criteria` of your Report: the review reads them as this Ticket's criteria. When the text is too unclear to write them, say so in `## Gaps` and change nothing.