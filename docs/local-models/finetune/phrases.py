#!/usr/bin/env python3
"""Write ampm.jsonl: schedule phrases with a bare hour whose activity decides between AM and PM.

The lists were written without reading the scored `ampm`, `real` or `realistic` cases. Phrases that still resemble a
scored case are dropped here, with the same measure as classifier/train.py.
"""
import json
import random
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import benchmark
import rules

# (hours, answer, activities). An activity stands only at hours where nearly everyone would agree.
GROUPS = [
    # Evening, although the hour alone says morning.
    ((7, 8), "오후", "동기들이랑 삼겹살|팀 회식|부서 송년회|신년회|고기 먹기|곱창집|이자카야 예약|와인바|친구랑 한잔|집들이|처가 식구들 외식"
     "|뷔페 디너|퇴근 후 필라테스|퇴근하고 헬스장|야간 진료 치과|야간 수업|대학원 수업|직장인 밴드 합주|독서 모임 뒤 맥주|풋살 경기|사회인 야구 연습"
     "|배드민턴 동호회|클라이밍 번개|뮤지컬 관람|연극 보기|오케스트라 연주회|재즈바 공연|프로야구 직관|농구 직관|축구 국대 경기|배구 경기 관람"
     "|영화 보고 저녁 먹기|야경 보러 가기|불꽃축제|한강 치맥|야시장|동네 반상회|입주민 회의|학부모 총회 저녁반|온라인 스터디|퇴근길 장보기"
     "|아내 퇴근 픽업|남편이랑 외식|파스타집 예약|오마카세|소개팅|데이트|생일파티 고깃집|전골집 모임|동창들이랑 술|환송회|팀장님 송별회|상갓집 조문"
     "|금요 예배|수요 예배|구역 모임|성가대 연습|레이드 약속|게임 접속|넷플릭스 같이 보기|아이 목욕시키기|저녁상 차리기|양꼬치 먹기|족발 시켜먹기"),
    ((9, 10), "오후", "아이 재우기|심야 영화|드라마 본방|예능 본방사수|치킨 시켜서 축구 보기|2차 호프집|대리운전 부르기|야식 배달|학원 끝나는 딸 데리러 가기"
     "|독서실 아들 픽업|야자 끝나고 픽업|자기 전 약 먹기|막걸리 한잔 더|포장마차|나이트 출근|야간조 투입|야간 근무 시작|길드전|디스코드 모임|챔스 중계 기다리기"
     "|퇴근하는 언니 마중|심야버스 타기|야간 산책 후 맥주|라디오 심야방송|노래방 2차|아기 막수|불 끄고 취침"),
    ((11,), "오후", "취침|잠자리 들기|심야 영화|나이트 근무 시작|야식 라면|막차 타기|챔스 경기 시청|프리미어리그 중계|나이트 인계|대리 불러 귀가|새해 카운트다운 준비"),
    # Early morning, although the hour alone says afternoon.
    ((4, 5, 6), "오전", "인천공항 출발|공항 리무진 타기|제주 첫 비행기|KTX 첫차|첫차 타고 출장|일출 보러 출발|해돋이 산행|지리산 종주 시작|한라산 입산|새벽시장 장보기"
     "|수산시장 경매 구경|배낚시 출항|갯바위 낚시 출발|골프 라운딩 출발|1부 티업|마라톤 대회장 이동|기상 후 러닝|알람 맞추고 일어나기|미라클모닝|새벽기도회"
     "|새벽 수영반|오픈조 출근|빵집 오픈 준비|첫 타임 헬스|데이 근무 출근 준비|김장 배추 받으러 출발|벌초하러 출발|성묘길 출발|귀성길 출발|스키장 셔틀 탑승"
     "|수능 도시락 싸기|소풍 김밥 싸기|신문 배달|우유 배달|운해 촬영 출사|국 끓이고 출근|농장 일 나가기|모내기 시작|텃밭 물주기 전 기상|캠핑장 철수 전 일출"),
    ((6,), "오전", "기상|출근길 러닝|아침밥 차리기|조기축구|등산 동호회 집합|관광버스 탑승|골프장 도착|새벽 요가|건강검진 전 금식 확인|데이 출근|첫 수업 전 수영"),
    # Morning, as the hour says.
    ((7, 8), "오전", "기상|출근|아침 식사|등교 준비|아이 등원|스쿨버스 태우기|조찬 모임|조깅|등산 출발|데이 근무|수학여행 집합|체험학습 버스 출발|건강검진 공복 방문"
     "|혈액검사 채혈|수술 입원 수속|수능 입실|토익 시험장 출발|자격증 시험 입실|운동회 준비|결혼식 메이크업|신부 화장|이사 업체 도착|이삿짐 싸기|출장 KTX"
     "|김포공항 출발|조식 뷔페|호텔 조식|아파트 단수 시작|예초 작업|마라톤 출발|교통 봉사|녹색어머니 봉사|아침 회진|분리수거 내놓기|차 막히기 전 출발"),
    ((9, 10, 11), "오전", "은행 업무|주민센터 방문|구청 민원|운전면허 갱신|건강검진|위내시경|대장내시경|정형외과 물리치료|소아과 예방접종|영유아 검진|초음파 검사|치과 스케일링"
     "|한의원|안과 정기검진|피부과|면접|주간 회의|임원 보고|화상회의|신입 교육|워크숍 출발|세미나 등록|입학식|졸업식|유치원 상담|어린이집 오리엔테이션|참관 수업"
     "|체육대회|주일 예배|미사|브런치|카페 오픈런|백화점 오픈런|에어컨 설치 기사|인터넷 설치|정수기 점검|가스 안전점검|자동차 정기검사|타이어 교체|엔진오일 교환"
     "|부동산 잔금|전세 계약|이사|입주 청소|호텔 체크아웃|펜션 퇴실|렌터카 인수|동물병원 접종|강아지 미용|문화센터 아기 수업|놀이공원 입장|박물관 관람|수목원"
     "|결혼식장 도착|상견례 장소 답사|콘서트 티켓팅|수강신청|청약 접수|중고거래|헌혈|도서관|공판 출석|세무서 방문|택배 접수|김장|대청소|이불 빨래|요가|수영 강습"),
    # Afternoon, as the hour says.
    ((1, 2, 3), "오후", "결혼식|돌잔치|점심 약속|늦은 점심|커피 약속|치과|피부과 시술|내과 진료|물리치료|도수치료|미용실 펌|네일아트|왁싱|면접|팀 회의|거래처 미팅|고객사 방문"
     "|화상회의|교육 이수|아이 하원|유치원 하원|학부모 상담|방문 과외|피아노 레슨|태권도|축구교실|키즈카페|동물원|전시회|영화|낮 공연|볼링|당구|스크린골프|집 보러 가기"
     "|부동산 계약|은행 상담|호텔 체크인|펜션 입실|헌혈|봉사활동|주말 농장|중고거래|가구 배송|에어컨 청소|정수기 필터 교체|자동차 점검|세차|장보기|코스트코|병문안"
     "|어린이집 행사|발표회|졸업작품 전시|예방접종|한의원|성당 교리|스터디|이발|안경 맞추기|퇴원 수속|산후조리원 방문|백일 촬영|가족사진|이브닝 출근"),
    ((4, 5, 6), "오후", "아이 하원|학원 데려다주기|피아노 학원|수학 학원|퇴근|칼퇴|데이 퇴근|저녁 준비|저녁 약속|고깃집 예약|치과|미용실|염색|정형외과|한의원|카페에서 수다|소개팅"
     "|동창 모임|가족 외식|생신 식사|회식|환갑잔치|칠순잔치|돌잔치 2부|키즈카페|수영장|태권도 심사|축구 경기|야구 직관|콘서트 입장|뮤지컬 공연|버스킹|영화 예매|노을 보기"
     "|한강 피크닉|캠핑장 도착|바베큐 파티|호텔 체크인|면접|팀 회의|주간 보고|거래처 미팅|퇴근 전 회의|택배 픽업|세탁소 찾기|마트 장보기|강아지 산책|헬스 PT|필라테스"
     "|배드민턴|볼링 모임|조문|병문안|부모님 댁 방문|선배 결혼식|과외|스터디|합창 연습|동아리 모임|방과후 픽업|어린이집 연장반 하원|귀가"),
]
NATIVE = {v: k for k, v in rules.NATIVE_HOURS.items()}
WHO = ("엄마", "아빠", "지우", "민서", "남편", "와이프", "언니", "팀", "친구들", "애들")
PLACE = ("강남", "홍대", "수원", "본가", "회사 앞", "판교", "시청", "2층", "부산", "동네")


def spell(hour, rng):
    clock = f"{hour}시" if rng.random() < .85 else f"{NATIVE[hour]}시"
    roll = rng.random()
    if roll < .15:
        return clock + rng.choice(("반", " 반"))
    if roll < .25:
        return clock + rng.choice((" 10분", " 20분", "30분", " 40분"))
    if roll < .33:
        return f"{hour}:{rng.choice(('00', '20', '30', '40'))}"
    return clock


def phrase(hour, activity, rng):
    clock, roll = spell(hour, rng), rng.random()
    if roll < .18:
        activity = f"{rng.choice(WHO)} {activity}"
    elif roll < .32:
        activity = f"{rng.choice(PLACE)} {activity}"
    form = rng.random()
    if form < .42:
        return f"{activity} {clock}"
    if form < .80:
        return f"{clock} {activity}"
    if form < .88:
        return f"{clock}에 {activity}"
    if form < .94:
        return f"{activity}({clock})"
    return f"{activity} {clock}{rng.choice(('쯤', '까지', '부터'))}"


def resembles(text, scored):
    grams = benchmark_bigrams(text)
    return any(len(grams & other) >= .5 * len(grams | other) for other in scored)


def benchmark_bigrams(text):
    """Same measure as bigrams() in classifier/train.py, which cannot be imported without torch."""
    text = re.sub(r"[\s\W]", "", re.sub(r"\d+", "0", text))
    return {text[i:i + 2] for i in range(len(text) - 1)}


def main():
    rng = random.Random(0)
    scored = [benchmark_bigrams(case["text"]) for case in benchmark.load_cases()]
    rows, seen, dropped = [], set(), 0
    for hours, answer, activities in GROUPS:
        for activity in activities.split("|"):
            for hour in hours if len(hours) < 3 else rng.sample(hours, 2):
                text = phrase(hour, activity, rng)
                key = re.sub(r"\s", "", text)
                if key in seen or not rules.bare_hour(text):
                    continue
                seen.add(key)
                if resembles(text, scored):
                    dropped += 1
                    continue
                rows.append({"text": text, "answer": answer, "activity": activity})
    rng.shuffle(rows)
    (HERE / "ampm.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows), encoding="utf-8")
    against = sum(rules.parse(r["text"])["start"] != rules.parse(r["text"], r["answer"])["start"] for r in rows)
    print(f"{len(rows)} phrases, {sum(r['answer'] == '오전' for r in rows)} AM, {against} where the rules are wrong; "
          f"{dropped} dropped because they resemble a case")


if __name__ == "__main__":
    main()
