{{/* The release name is the app name, so every resource is simply called after the app. */}}

{{- define "golden-path.selectorLabels" -}}
app.kubernetes.io/name: {{ .Release.Name }}
{{- end }}

{{- define "golden-path.labels" -}}
{{ include "golden-path.selectorLabels" . }}
app.kubernetes.io/part-of: {{ .Values.partOf }}
team: {{ .Values.team }}
env: {{ .Values.env }}
{{- end }}
